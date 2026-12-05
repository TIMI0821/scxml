///|
/// Pure MoonBit ES5 Regular Expression Matcher for W3C SCXML 1.0 §B.2
/// ECMAScript Data Model (`RegExp`, `/pat/flags`, `.test`, `.exec`,
/// `String.match`, `String.search`, `String.replace`, `String.split`).
///
/// Supports anchors (`^`, `$`, `\b`, `\B`), character classes (`[abc]`, `[^a-z]`,
/// `\d`, `\D`, `\w`, `\W`, `\s`, `\S`, `.`), alternation (`|`), grouping (`(...)`),
/// greedy & lazy quantifiers (`*`, `+`, `?`, `*?`, `+?`, `??`, `{n}`, `{n,m}`),
/// and `i` (ignoreCase) / `g` (global) flags.

///|
priv enum ReNode {
  ReEmpty
  ReLit(Char)
  ReAny
  ReAnchorStart
  ReAnchorEnd
  ReWordBound(Bool) // true = \b, false = \B
  ReClass(Bool, Array[(Char, Char)], Array[Char]) // negated, ranges, shorthand codes
  ReSeq(Array[ReNode])
  ReAlt(ReNode, ReNode)
  ReRepeat(ReNode, Int32, Int32, Bool) // inner, min, max (-1 = inf), greedy
}

///|
priv struct ReParser {
  chars : Array[Char]
  mut pos : Int32
}

///|
fn ReParser::peek(self : ReParser) -> Char? {
  if self.pos < self.chars.length() {
    Some(self.chars[self.pos])
  } else {
    None
  }
}

///|
fn ReParser::advance(self : ReParser) -> Char? {
  let c = self.peek()
  if self.pos < self.chars.length() {
    self.pos += 1
  }
  c
}

///|
fn parse_regex_pattern(pat : String) -> ReNode {
  let p : ReParser = { chars: pat.to_array(), pos: 0, }
  p.parse_alt()
}

///|
fn ReParser::parse_alt(self : ReParser) -> ReNode {
  let mut left = self.parse_seq()
  while self.peek() == Some('|') {
    ignore(self.advance())
    let right = self.parse_seq()
    left = ReAlt(left, right)
  }
  left
}

///|
fn ReParser::parse_seq(self : ReParser) -> ReNode {
  let items : Array[ReNode] = []
  while true {
    match self.peek() {
      None | Some('|') | Some(')') => break
      _ => items.push(self.parse_quant())
    }
  }
  if items.is_empty() {
    ReEmpty
  } else if items.length() == 1 {
    items[0]
  } else {
    ReSeq(items)
  }
}

///|
fn ReParser::parse_quant(self : ReParser) -> ReNode {
  let atom = self.parse_atom()
  match self.peek() {
    Some('*') => {
      ignore(self.advance())
      let greedy = if self.peek() == Some('?') {
        ignore(self.advance())
        false
      } else {
        true
      }
      ReRepeat(atom, 0, -1, greedy)
    }
    Some('+') => {
      ignore(self.advance())
      let greedy = if self.peek() == Some('?') {
        ignore(self.advance())
        false
      } else {
        true
      }
      ReRepeat(atom, 1, -1, greedy)
    }
    Some('?') => {
      ignore(self.advance())
      let greedy = if self.peek() == Some('?') {
        ignore(self.advance())
        false
      } else {
        true
      }
      ReRepeat(atom, 0, 1, greedy)
    }
    Some('{') => {
      let saved = self.pos
      ignore(self.advance())
      match self.parse_int_opt() {
        Some(min_n) => {
          let mut max_n = min_n
          if self.peek() == Some(',') {
            ignore(self.advance())
            match self.parse_int_opt() {
              Some(m) => max_n = m
              None => max_n = -1
            }
          }
          if self.peek() == Some('}') {
            ignore(self.advance())
            let greedy = if self.peek() == Some('?') {
              ignore(self.advance())
              false
            } else {
              true
            }
            ReRepeat(atom, min_n, max_n, greedy)
          } else {
            self.pos = saved
            atom
          }
        }
        None => {
          self.pos = saved
          atom
        }
      }
    }
    _ => atom
  }
}

///|
fn ReParser::parse_int_opt(self : ReParser) -> Int32? {
  let mut acc = 0
  let mut found = false
  while true {
    match self.peek() {
      Some(c) if c >= '0' && c <= '9' => {
        found = true
        acc = acc * 10 + (c.to_int() - 48)
        ignore(self.advance())
      }
      _ => break
    }
  }
  if found {
    Some(acc)
  } else {
    None
  }
}

///|
fn ReParser::parse_atom(self : ReParser) -> ReNode {
  match self.advance() {
    None => ReEmpty
    Some('^') => ReAnchorStart
    Some('$') => ReAnchorEnd
    Some('.') => ReAny
    Some('(') => {
      // Support `(?:...)` non-capturing group prefix
      if self.peek() == Some('?') &&
        self.pos + 1 < self.chars.length() &&
        self.chars[self.pos + 1] == ':' {
        self.pos += 2
      }
      let inner = self.parse_alt()
      if self.peek() == Some(')') {
        ignore(self.advance())
      }
      inner
    }
    Some('[') => self.parse_char_class()
    Some('\\') =>
      match self.advance() {
        None => ReLit('\\')
        Some('d') => ReClass(false, [], ['d'])
        Some('D') => ReClass(true, [], ['d'])
        Some('w') => ReClass(false, [], ['w'])
        Some('W') => ReClass(true, [], ['w'])
        Some('s') => ReClass(false, [], ['s'])
        Some('S') => ReClass(true, [], ['s'])
        Some('b') => ReWordBound(true)
        Some('B') => ReWordBound(false)
        Some('n') => ReLit('\n')
        Some('r') => ReLit('\r')
        Some('t') => ReLit('\t')
        Some(other) => ReLit(other)
      }
    Some(c) => ReLit(c)
  }
}

///|
fn ReParser::parse_char_class(self : ReParser) -> ReNode {
  let negated = if self.peek() == Some('^') {
    ignore(self.advance())
    true
  } else {
    false
  }
  let ranges : Array[(Char, Char)] = []
  let shorts : Array[Char] = []
  while true {
    match self.peek() {
      None => break
      Some(']') => {
        ignore(self.advance())
        break
      }
      Some('\\') => {
        ignore(self.advance())
        match self.advance() {
          Some('d') => shorts.push('d')
          Some('w') => shorts.push('w')
          Some('s') => shorts.push('s')
          Some('n') => ranges.push(('\n', '\n'))
          Some('r') => ranges.push(('\r', '\r'))
          Some('t') => ranges.push(('\t', '\t'))
          Some(ch) => ranges.push((ch, ch))
          None => ()
        }
      }
      Some(lo) => {
        ignore(self.advance())
        if self.peek() == Some('-') &&
          self.pos + 1 < self.chars.length() &&
          self.chars[self.pos + 1] != ']' {
          ignore(self.advance())
          match self.advance() {
            Some(hi) => ranges.push((lo, hi))
            None => ranges.push((lo, lo))
          }
        } else {
          ranges.push((lo, lo))
        }
      }
    }
  }
  ReClass(negated, ranges, shorts)
}

///|
fn re_char_lower(c : Char) -> Char {
  if c >= 'A' && c <= 'Z' {
    (c.to_int() + 32).unsafe_to_char()
  } else {
    c
  }
}

///|
fn re_is_word(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == '_'
}

///|
fn re_is_space(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

///|
fn re_match_class(
  neg : Bool,
  ranges : Array[(Char, Char)],
  shorts : Array[Char],
  ch : Char,
  icase : Bool,
) -> Bool {
  let c = if icase { re_char_lower(ch) } else { ch }
  let mut hit = false
  for r in ranges {
    let (lo, hi) = r
    let lo2 = if icase { re_char_lower(lo) } else { lo }
    let hi2 = if icase { re_char_lower(hi) } else { hi }
    if c >= lo2 && c <= hi2 {
      hit = true
      break
    }
  }
  if !hit {
    for sh in shorts {
      if (sh == 'd' && ch >= '0' && ch <= '9') ||
        (sh == 'w' && re_is_word(ch)) ||
        (sh == 's' && re_is_space(ch)) {
        hit = true
        break
      }
    }
  }
  if neg {
    !hit
  } else {
    hit
  }
}

///|
/// Return all reachable end positions matching `node` starting at `pos`.
fn re_match_at(
  node : ReNode,
  chars : Array[Char],
  pos : Int32,
  icase : Bool,
) -> Array[Int32] {
  match node {
    ReEmpty => [pos]
    ReAnchorStart => if pos == 0 { [pos] } else { [] }
    ReAnchorEnd => if pos == chars.length() { [pos] } else { [] }
    ReWordBound(want_bound) => {
      let prev_w = pos > 0 && re_is_word(chars[pos - 1])
      let cur_w = pos < chars.length() && re_is_word(chars[pos])
      let is_b = prev_w != cur_w
      if is_b == want_bound {
        [pos]
      } else {
        []
      }
    }
    ReAny =>
      if pos < chars.length() && chars[pos] != '\n' && chars[pos] != '\r' {
        [pos + 1]
      } else {
        []
      }
    ReLit(expected) =>
      if pos < chars.length() {
        let ok = if icase {
          re_char_lower(chars[pos]) == re_char_lower(expected)
        } else {
          chars[pos] == expected
        }
        if ok {
          [pos + 1]
        } else {
          []
        }
      } else {
        []
      }
    ReClass(neg, ranges, shorts) =>
      if pos < chars.length() &&
        re_match_class(neg, ranges, shorts, chars[pos], icase) {
        [pos + 1]
      } else {
        []
      }
    ReSeq(items) => {
      let mut states : Array[Int32] = [pos]
      for it in items {
        let next_states : Array[Int32] = []
        for s in states {
          for ns in re_match_at(it, chars, s, icase) {
            if !next_states.contains(ns) {
              next_states.push(ns)
            }
          }
        }
        states = next_states
        if states.is_empty() {
          break
        }
      }
      states
    }
    ReAlt(a, b) => {
      let out = re_match_at(a, chars, pos, icase)
      for p in re_match_at(b, chars, pos, icase) {
        if !out.contains(p) {
          out.push(p)
        }
      }
      out
    }
    ReRepeat(inner, min_n, max_n, greedy) => {
      let levels : Array[Array[Int32]] = [[pos]]
      let limit = if max_n < 0 { chars.length() - pos + 1 } else { max_n }
      let mut k = 0
      while k < limit {
        let cur = levels[k]
        let nxt : Array[Int32] = []
        for p in cur {
          for np in re_match_at(inner, chars, p, icase) {
            // Avoid infinite zero-width repetition loops
            if np > p || k < min_n {
              if !nxt.contains(np) {
                nxt.push(np)
              }
            }
          }
        }
        if nxt.is_empty() {
          break
        }
        levels.push(nxt)
        k += 1
      }
      let out : Array[Int32] = []
      if greedy {
        let mut idx = levels.length() - 1
        while idx >= min_n {
          for p in levels[idx] {
            if !out.contains(p) {
              out.push(p)
            }
          }
          idx -= 1
        }
      } else {
        let mut idx = min_n
        while idx < levels.length() {
          for p in levels[idx] {
            if !out.contains(p) {
              out.push(p)
            }
          }
          idx += 1
        }
      }
      out
    }
  }
}

///|
/// Find the first match `(start_char_idx, end_char_idx)` in `text` starting at or after `from`.
fn regex_find_first(
  pattern : String,
  flags : String,
  text : String,
  from~ : Int32 = 0,
) -> (Int32, Int32)? {
  let node = parse_regex_pattern(pattern)
  let chars = text.to_array()
  let icase = flags.contains("i")
  let mut start = if from < 0 { 0 } else { from }
  while start <= chars.length() {
    let ends = re_match_at(node, chars, start, icase)
    if !ends.is_empty() {
      return Some((start, ends[0]))
    }
    start += 1
  }
  None
}

///|
fn regex_slice_chars(chars : Array[Char], lo : Int32, hi : Int32) -> String {
  let buf = StringBuilder()
  for i = lo; i < hi && i < chars.length(); i = i + 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn regex_test(pattern : String, flags : String, text : String) -> Bool {
  regex_find_first(pattern, flags, text) is Some(_)
}

///|
fn regex_match_all(
  pattern : String,
  flags : String,
  text : String,
) -> Array[String] {
  let chars = text.to_array()
  let out : Array[String] = []
  let global = flags.contains("g")
  let mut pos = 0
  while pos <= chars.length() {
    match regex_find_first(pattern, flags, text, from=pos) {
      None => break
      Some((s, e)) => {
        out.push(regex_slice_chars(chars, s, e))
        if !global {
          break
        }
        pos = if e > s { e } else { s + 1 }
      }
    }
  }
  out
}

///|
fn regex_replace(
  pattern : String,
  flags : String,
  text : String,
  replacement : String,
) -> String {
  let chars = text.to_array()
  let global = flags.contains("g")
  let buf = StringBuilder()
  let mut pos = 0
  while pos <= chars.length() {
    match regex_find_first(pattern, flags, text, from=pos) {
      None => {
        buf.write_string(regex_slice_chars(chars, pos, chars.length()))
        break
      }
      Some((s, e)) => {
        buf.write_string(regex_slice_chars(chars, pos, s))
        buf.write_string(replacement)
        if !global {
          buf.write_string(regex_slice_chars(chars, e, chars.length()))
          break
        }
        pos = if e > s {
          e
        } else {
          if s < chars.length() {
            buf.write_char(chars[s])
          }
          s + 1
        }
      }
    }
  }
  buf.to_string()
}

///|
fn regex_split(
  pattern : String,
  flags : String,
  text : String,
) -> Array[String] {
  let chars = text.to_array()
  let out : Array[String] = []
  let mut pos = 0
  while pos <= chars.length() {
    match regex_find_first(pattern, flags, text, from=pos) {
      None => {
        out.push(regex_slice_chars(chars, pos, chars.length()))
        break
      }
      Some((s, e)) => {
        out.push(regex_slice_chars(chars, pos, s))
        pos = if e > s { e } else { s + 1 }
        if pos > chars.length() {
          break
        }
      }
    }
  }
  out
}
