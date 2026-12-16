import definition
import gleam/json
import gleam/set
import gleeunit
import rules.{Action, Reply, visible}

pub fn main() {
  gleeunit.main()
}

const hidden = Action(True, False, False, True)

pub fn round_trip_test() {
  let rules = definition.defaults(True, 200, "message => false")
  assert rules |> definition.encode |> json.to_string |> definition.parse
    == Ok(rules)
}

pub fn exclusive_quotes_test() {
  let replies = [
    Reply("A", "", [], hidden),
    Reply("B", "", [], visible),
    Reply("C", "", ["A", "B"], visible),
    Reply("E", "", ["D", "A"], visible),
    Reply("D", "", ["A"], visible),
    Reply("F", "", ["A", "missing"], visible),
    Reply("G", "", ["C"], visible),
  ]
  assert rules.hidden_replies(replies, True, False)
    == set.from_list(["A", "D", "E"])
  assert rules.hidden_replies(replies, False, False) == set.from_list(["A"])
}

pub fn partial_and_nonrecursive_test() {
  let replies = [
    Reply("A", "", [], Action(True, False, False, False)),
    Reply("B", "", ["A"], visible),
    Reply("C", "", [], Action(False, True, False, True)),
    Reply("D", "", ["C"], visible),
    Reply("E", "", [], Action(False, False, True, True)),
    Reply("F", "", ["E"], visible),
  ]
  assert rules.hidden_replies(replies, True, False) == set.from_list(["A"])
}

pub fn poster_test() {
  let replies = [
    Reply("A", "first", [], hidden),
    Reply("B", "first", [], visible),
    Reply("C", "second", ["B"], visible),
    Reply("D", "second", [], visible),
    Reply("E", "", [], hidden),
    Reply("F", "", [], visible),
  ]
  assert rules.hidden_replies(replies, True, True)
    == set.from_list(["A", "B", "C", "D", "E"])
  assert rules.hidden_replies(replies, False, True)
    == set.from_list(["A", "B", "E"])
}
