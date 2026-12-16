import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/float
import gleam/json
import gleam/list
import gleam/result

type Profiles =
  Dict(String, List(Float))

pub opaque type Model {
  Model(image: Profiles, text: Profiles)
}

pub type Input {
  DinoEmbedding(List(Float))
  TextFeatures(List(Float))
}

pub fn load(data: String) -> Result(Model, json.DecodeError) {
  let profiles = decode.dict(decode.string, decode.list(decode.float))
  let decoder = {
    use image <- decode.field("image", profiles)
    use text <- decode.field("text", profiles)
    decode.success(Model(image, text))
  }
  json.parse(data, decoder)
}

pub fn scores(model: Model, input: Input) -> Result(Dict(String, Float), Nil) {
  let #(profiles, vector) = case input {
    DinoEmbedding(values) -> #(model.image, values)
    TextFeatures(values) -> #(model.text, values)
  }
  let squared_length = list.fold(vector, 0.0, fn(sum, x) { sum +. x *. x })
  use length <- result.try(float.square_root(squared_length))
  use scores, #(label, centroid) <- list.try_fold(
    dict.to_list(profiles),
    dict.new(),
  )
  use pairs <- result.try(list.strict_zip(vector, centroid))
  let product = list.fold(pairs, 0.0, fn(sum, pair) { sum +. pair.0 *. pair.1 })
  use score <- result.map(float.divide(product, length))
  dict.insert(scores, label, score)
}

pub fn labels(model: Model) {
  #(dict.keys(model.image), dict.keys(model.text))
}
