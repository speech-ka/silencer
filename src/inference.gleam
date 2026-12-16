import definition.{type Rule}
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/float
import gleam/javascript/array.{type Array}
import gleam/json
import gleam/list
import gleam/option.{None, Some}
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

pub fn merge(current: Model, incoming: Model) -> Model {
  Model(
    dict.merge(current.image, incoming.image),
    dict.merge(current.text, incoming.text),
  )
}

pub fn serialize(model: Model) -> String {
  let encode = fn(profiles) {
    json.dict(profiles, fn(label) { label }, fn(values) {
      json.array(values, json.float)
    })
  }
  json.object([#("image", encode(model.image)), #("text", encode(model.text))])
  |> json.to_string
}

fn uses_image(criterion, model: Model) {
  case criterion {
    definition.Group(_, children) -> list.any(children, uses_image(_, model))
    definition.Classifier("image", label, _) -> dict.has_key(model.image, label)
    _ -> False
  }
}

pub fn classifier(rules: List(Rule), source: String) {
  case load(source) {
    Error(_) -> None
    Ok(model) ->
      case
        list.any(rules, fn(rule) {
          rule.enabled && uses_image(rule.group, model)
        })
      {
        False -> None
        True ->
          Some(fn(tiles: Array(Array(Float))) {
            array.to_list(tiles)
            |> list.fold(dict.new(), fn(best, tile) {
              let values = DinoEmbedding(array.to_list(tile))
              case scores(model, values) {
                Error(_) -> best
                Ok(matches) -> dict.combine(best, matches, float.max)
              }
            })
            |> json.dict(fn(label) { label }, fn(value) {
              json.float(float.min(100.0, 100.0 *. value))
            })
          })
      }
  }
}
