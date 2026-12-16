import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/result
import gleam/string

pub type Rule {
  Rule(
    name: String,
    enabled: Bool,
    action: String,
    recursive: Bool,
    group: Criterion,
  )
}

pub type Criterion {
  Group(operator: String, children: List(Criterion))
  Count(field: String, comparison: String, value: Int)
  Regex(field: String, negate: Bool, flags: String, patterns: List(String))
  Script(source: String)
  Classifier(kind: String, label: String, confidence: Int)
}

pub fn defaults(length: Bool, limit: Int, source: String) {
  let builtin = [
    Rule(
      "Long replies",
      length,
      "hide",
      True,
      Group("all", [Count("length", ">", limit)]),
    ),
    Rule(
      "Many links or quotes",
      True,
      "hide",
      True,
      Group("all", [
        Group("any", [Count("urls", ">", 5), Count("quotes", ">", 5)]),
        Count("length", ">", 100),
      ]),
    ),
  ]
  case source {
    "" -> builtin
    _ ->
      list.append(builtin, [
        Rule("Custom rule", True, "hide", True, Group("all", [Script(source)])),
      ])
  }
}

pub fn encode(rules: List(Rule)) {
  json.array(rules, fn(rule) {
    json.object([
      #("name", json.string(rule.name)),
      #("enabled", json.bool(rule.enabled)),
      #("action", json.string(rule.action)),
      #("recursive", json.bool(rule.recursive)),
      #("group", encode_criterion(rule.group)),
    ])
  })
}

fn encode_criterion(criterion) {
  let #(kind, fields) = case criterion {
    Group(operator, children) -> #("group", [
      #("operator", json.string(operator)),
      #("children", json.array(children, encode_criterion)),
    ])
    Count(field, comparison, value) -> #("count", [
      #("field", json.string(field)),
      #("comparison", json.string(comparison)),
      #("value", json.int(value)),
    ])
    Regex(field, negate, flags, patterns) -> #("regex", [
      #("field", json.string(field)),
      #("negate", json.bool(negate)),
      #("flags", json.string(flags)),
      #("patterns", json.array(patterns, json.string)),
    ])
    Script(source) -> #("script", [#("source", json.string(source))])
    Classifier(kind, label, confidence) -> #(kind, [
      #("label", json.string(label)),
      #("confidence", json.int(confidence)),
    ])
  }
  json.object([#("type", json.string(kind)), ..fields])
}

pub fn from_javascript(name, source, whole) {
  let source = string.replace(source, "\r\n", "\n")
  case string.split_once(source, "const rules = ") {
    Ok(#(prefix, body)) if prefix == "function silencer(message) {\n  " -> {
      use #(data, _) <- result.try(string.split_once(body, ";\n  return ("))
      parse(data) |> result.replace_error(Nil)
    }
    _ if !whole ->
      Ok([
        Rule(
          string.remove_suffix(name, ".js"),
          False,
          "hide",
          True,
          Group("all", [Script(source)]),
        ),
      ])
    _ -> Error(Nil)
  }
}

pub fn parse(data: String) {
  let rule = {
    use name <- decode.field("name", decode.string)
    use enabled <- decode.field("enabled", decode.bool)
    use action <- decode.field("action", decode.string)
    use recursive <- decode.field("recursive", decode.bool)
    use group <- decode.field("group", criterion())
    let rule = Rule(name, enabled, action, recursive, group)
    case group {
      Group(..) -> decode.success(rule)
      _ -> decode.failure(rule, "rule group")
    }
  }
  json.parse(data, decode.list(rule))
}

fn criterion() {
  use kind <- decode.field("type", decode.string)
  case kind {
    "group" -> {
      use operator <- decode.field("operator", decode.string)
      use children <- decode.field(
        "children",
        decode.list(decode.recursive(criterion)),
      )
      decode.success(Group(operator, children))
    }
    "count" -> {
      use field <- decode.field("field", decode.string)
      use comparison <- decode.field("comparison", decode.string)
      use value <- decode.field("value", decode.int)
      decode.success(Count(field, comparison, value))
    }
    "regex" -> {
      use field <- decode.field("field", decode.string)
      use negate <- decode.field("negate", decode.bool)
      use flags <- decode.field("flags", decode.string)
      use patterns <- decode.field("patterns", decode.list(decode.string))
      decode.success(Regex(field, negate, flags, patterns))
    }
    "script" -> {
      use source <- decode.field("source", decode.string)
      decode.success(Script(source))
    }
    "image" | "text" -> {
      use label <- decode.field("label", decode.string)
      use confidence <- decode.field("confidence", decode.int)
      decode.success(Classifier(kind, label, confidence))
    }
    _ -> decode.failure(Script(""), "criterion")
  }
}
