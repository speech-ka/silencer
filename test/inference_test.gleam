import gleam/dict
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
