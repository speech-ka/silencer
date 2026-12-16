import browser
import definition.{
  type Criterion, type Rule, Classifier, Count, Group, Regex, Rule, Script,
}
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import plinth/browser/element.{type Element}
import plinth/browser/event
import ui

const types = [
  #("length", "Text length"),
  #("quotes", "Quote count"),
  #("spoilers", "Spoiler count"),
  #("urls", "URL count"),
  #("files", "File count"),
  #("regex", "Regular expression"),
  #("script", "JavaScript"),
  #("image", "Image classification"),
  #("text", "Text classification"),
]

pub fn open(
  parent: Element,
  rule: Rule,
  save: fn(Rule) -> Nil,
  cancel: fn() -> Nil,
) {
  ui.clear(parent)
  let form = ui.add(parent, "form", "editor")
  let name = ui.input(form, "text", "Rule name", rule.name)
  element.set_attribute(name, "placeholder", "Rule name")
  element.set_attribute(name, "required", "")
  let options = ui.add(form, "div", "row")
  let action =
    ui.select(
      options,
      "Action",
      [
        #("hide", "Hide reply"),
        #("hideText", "Hide text"),
        #("hideImage", "Hide image"),
      ],
      rule.action,
    )
  let recursive =
    ui.checkbox(
      options,
      "Hide replies that quote only these posts",
      rule.recursive,
    )
  let group = ui.add(form, "div", "group")
  draw_group(group, rule.group, True)
  let buttons = ui.add(form, "div", "row")
  let submit = ui.text(buttons, "button", "Save rule")
  element.set_attribute(submit, "class", "primary")
  ui.button(buttons, "Cancel", cancel)
  let _ =
    element.add_event_listener(form, "submit", fn(submission) {
      event.prevent_default(submission)
      save(Rule(
        string.trim(ui.value(name)),
        rule.enabled,
        ui.value(action),
        element.get_checked(recursive),
        read_group(group),
      ))
    })
  element.focus(name)
}

fn draw_group(node, condition, root) {
  let assert Group(operator, children) = condition
  let header = ui.add(node, "div", "row")
  ui.select(
    header,
    "Group operator",
    [#("all", "AND · all"), #("any", "OR · any")],
    operator,
  )
  case root {
    False -> controls(header, node)
    True -> Nil
  }
  let entries = ui.add(node, "div", "entries")
  list.each(children, fn(child) { add_entry(entries, child) })
  let buttons = ui.add(node, "div", "row")
  ui.button(buttons, "+ Criterion", fn() {
    add_entry(entries, Count("length", ">", 100))
  })
  ui.button(buttons, "+ Group", fn() {
    add_entry(entries, Group("any", [Count("length", ">", 100)]))
  })
  Nil
}

fn controls(parent, node) {
  ui.button(parent, "Move down", fn() {
    case element.next_element_sibling(node) {
      Ok(next) -> {
        let _ = element.insert_adjacent_element(next, element.AfterEnd, node)
        Nil
      }
      Error(_) -> Nil
    }
  })
  ui.button(parent, "Remove", fn() { element.remove(node) })
  Nil
}

fn add_entry(entries, condition: Criterion) {
  case condition {
    Group(..) -> draw_group(ui.add(entries, "div", "group"), condition, False)
    _ -> {
      let node = ui.add(entries, "div", "criterion")
      let header = ui.add(node, "div", "row")
      let kind = case condition {
        Count(field, _, _) -> field
        Regex(..) -> "regex"
        Script(_) -> "script"
        Classifier(kind, _, _) -> kind
        Group(..) -> panic
      }
      let selector = ui.select(header, "Criterion", types, kind)
      controls(header, node)
      let fields = ui.add(node, "div", "fields")
      draw_fields(fields, condition)
      ui.listen(selector, "change", fn() {
        let next = case ui.value(selector) {
          "regex" -> Regex("text", False, "i", [""])
          "script" -> Script("")
          "image" as kind | "text" as kind -> Classifier(kind, "", 90)
          metric -> Count(metric, ">", 0)
        }
        ui.clear(fields)
        draw_fields(fields, next)
      })
    }
  }
}

fn number(parent, label, value) {
  let input = ui.input(parent, "number", label, int.to_string(value))
  element.set_attribute(input, "min", "0")
  element.set_attribute(input, "required", "")
  input
}

fn draw_fields(fields, criterion) {
  case criterion {
    Count(_, comparison, value) -> {
      ui.select(
        fields,
        "Comparison",
        [
          #(">", ">"),
          #(">=", "≥"),
          #("=", "="),
          #("!=", "≠"),
          #("<", "<"),
          #("<=", "≤"),
        ],
        comparison,
      )
      number(fields, "Value", value)
      Nil
    }
    Regex(field, negate, flags, patterns) -> {
      ui.select(
        fields,
        "Target",
        [#("text", "Text"), #("md5", "Image MD5")],
        field,
      )
      ui.select(
        fields,
        "Match",
        [#("any", "Match any"), #("none", "Match none")],
        case negate {
          True -> "none"
          False -> "any"
        },
      )
      let flags_input = ui.input(fields, "text", "Flags", flags)
      element.set_attribute(flags_input, "placeholder", "Flags")
      ui.text(
        fields,
        "small",
        "i ignore case · m line anchors · s dot includes line breaks · x ignore whitespace · u Unicode",
      )
      let items = ui.add(fields, "div", "patterns")
      list.each(patterns, add_pattern(items, _))
      ui.button(fields, "+ Pattern", fn() { add_pattern(items, "") })
      Nil
    }
    Script(source) -> {
      let code = ui.add(fields, "textarea", "script")
      element.set_attribute(code, "placeholder", schema)
      element.set_attribute(code, "aria-label", "JavaScript function")
      element.set_attribute(code, "spellcheck", "false")
      element.set_attribute(code, "required", "")
      element.set_value(code, source)
      ui.text(
        fields,
        "small",
        "Use trusted code only. Return true for the rule action or specify hide, hideText, hideImage and recursive. Earlier results follow display order within this rule.",
      )
      Nil
    }
    Classifier(kind, label, confidence) -> {
      let labels =
        browser.read("labels:" <> kind, "")
        |> string.split("\n")
        |> list.filter(fn(s) { s != "" })
      let options = case label != "" && !list.contains(labels, label) {
        True -> [#(label, label <> " (missing)")]
        False -> []
      }
      let models = list.map(labels, fn(label) { #(label, label) })
      let select =
        ui.select(
          fields,
          "Model",
          [#("", "Select model"), ..list.append(options, models)],
          label,
        )
      element.set_attribute(select, "required", "")
      let #(measure, help) = case kind {
        "image" -> #(
          "similarity",
          "When you enable this rule, you permit automatic downloads of the encoder, runtime and original images. Set the minimum cosine similarity to the profile.",
        )
        _ -> #("confidence", "Text inference is inactive.")
      }
      let threshold = number(fields, "Minimum " <> measure, confidence)
      element.set_attribute(threshold, "max", "100")
      ui.text(fields, "span", "% " <> measure)
      ui.text(fields, "small", help)
      Nil
    }
    Group(..) -> panic
  }
}

fn add_pattern(parent, source) {
  let row = ui.add(parent, "div", "row")
  let pattern = ui.add(row, "textarea", "pattern")
  element.set_attribute(pattern, "placeholder", "Pattern without / delimiters")
  element.set_attribute(pattern, "aria-label", "Pattern")
  element.set_attribute(pattern, "required", "")
  element.set_value(pattern, source)
  ui.button(row, "Remove pattern", fn() { element.remove(row) })
  Nil
}

fn read_group(node) {
  let operator = ui.field(node, ":scope > .row > select")
  let children =
    ui.all(node, ":scope > .entries > div")
    |> list.map(fn(child) {
      case element.matches(child, ".group") {
        True -> read_group(child)
        False -> read_entry(child)
      }
    })
  Group(operator, children)
}

fn read_entry(node) {
  let fields = ui.find(node, ".fields")
  case ui.field(node, ".row select") {
    "regex" ->
      Regex(
        ui.field(fields, "[aria-label=Target]"),
        ui.field(fields, "[aria-label=Match]") == "none",
        ui.field(fields, "input"),
        ui.all(fields, "textarea") |> list.map(ui.value),
      )
    "script" -> Script(ui.field(fields, "textarea") |> string.trim)
    kind -> {
      let value = ui.field(fields, "input") |> int.parse |> result.unwrap(-1)
      let choice = ui.field(fields, "select")
      case kind {
        "image" | "text" -> Classifier(kind, choice, value)
        _ -> Count(kind, choice, value)
      }
    }
  }
}

const schema =
  "/*
message = {
  site, board, thread, id, posterId, name,
  tripcode, subject, time, text: string,
  length: number, hasImage: boolean,
  quotes, spoilers, urls: string[],
  scores: { [label]: percent },
  files: [{ name, url, thumbnail, md5: string,
    scores: { [label]: percent } }],
  results: [{ type: string, matched: boolean,
    action: null | { hide, hideText,
      hideImage, recursive: boolean } }]
}
*/
message => ({ hide: message.length > 200 })"
