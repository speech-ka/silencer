import definition.{Classifier, Group, Rule}
import gleam/dict
import gleam/javascript/array
import gleam/json
import gleam/option.{None, Some}
import inference.{DinoEmbedding, TextFeatures}

pub fn profile_scores_test() {
  let assert Ok(model) =
    inference.load(
      "{\"image\":{\"first\":[1,0],\"second\":[0,1]},\"text\":{\"first\":[-1]}}",
    )
  let assert Ok(images) = inference.scores(model, DinoEmbedding([3.0, 4.0]))
  assert dict.get(images, "first") == Ok(0.6)
  assert dict.get(images, "second") == Ok(0.8)
  let assert Ok(text) = inference.scores(model, TextFeatures([2.0]))
  assert dict.get(text, "first") == Ok(-1.0)
  assert inference.scores(model, DinoEmbedding([1.0])) == Error(Nil)
}

pub fn image_rule_test() {
  let source = "{\"image\":{\"style\":[1,0]},\"text\":{}}"
  let group = Group("all", [Group("any", [Classifier("image", "style", 75)])])
  let rule = Rule("Style", True, "hide", False, group)
  let assert Some(score) = inference.classifier([rule], source)
  let tiles =
    array.from_list([array.from_list([4.0, 3.0]), array.from_list([0.0, 1.0])])
  assert json.to_string(score(tiles)) == "{\"style\":80}"
  assert inference.classifier([Rule(..rule, enabled: False)], source) == None
}
