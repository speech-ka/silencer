import definition.{Classifier, Group, Regex, Rule, Script}
import gleam/dynamic/decode
import gleam/json.{type Json}

@external(javascript, "./browser_ffi.mjs", "prepare")
fn prepare(data: Json) -> fn(Json) -> Json

fn check(rules, fields, action) {
  let evaluate = prepare(definition.encode(rules))
  let result = evaluate(json.object(fields)) |> json.to_string
  let decoder = {
    use value <- decode.field(action, decode.bool)
    decode.success(value)
  }
  let assert Ok(flag) = json.parse(result, decoder)
  flag
}

fn message(length, urls, quotes) {
  [
    #("length", json.int(length)),
    #("urls", json.object([#("length", json.int(urls))])),
    #("quotes", json.object([#("length", json.int(quotes))])),
  ]
}

pub fn defaults_test() {
  let rules = definition.defaults(True, 200, "")
  assert !check(rules, message(200, 0, 0), "hide")
  assert check(rules, message(201, 0, 0), "hide")
  assert !check(rules, message(100, 6, 6), "hide")
  assert check(rules, message(101, 6, 0), "hide")
  assert check(rules, message(101, 0, 6), "hide")
  assert !check(rules, message(101, 5, 5), "hide")
}

pub fn prior_results_test() {
  let criteria =
    Group("all", [
      Regex("text", False, "imx", ["^no$", "^se\ncond$"]),
      Regex("text", True, "i", ["excluded"]),
      Script("message => ({hideText: message.results.every(r => r.matched)})"),
    ])
  let rules = [Rule("Lines", True, "hide", True, criteria)]
  assert check(rules, [#("text", json.string("first\nSECOND"))], "hideText")
  assert !check(rules, [#("text", json.string("excluded\nsecond"))], "hideText")
  assert !check(rules, [#("text", json.string("second"))], "hide")
}

pub fn classification_test() {
  let criteria = Group("all", [Classifier("text", "style", 90)])
  let rules = [Rule("Writing style", True, "hide", False, criteria)]
  let fields = [#("scores", json.object([#("style", json.int(90))]))]
  assert !check(rules, [], "hide")
  assert check(rules, fields, "hide")
  assert !check(rules, fields, "recursive")
}
