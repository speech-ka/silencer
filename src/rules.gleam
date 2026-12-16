import gleam/list
import gleam/set.{type Set}

pub type Action {
  Action(hide: Bool, hide_text: Bool, hide_image: Bool, recursive: Bool)
}

pub const visible = Action(False, False, False, False)

pub fn combine(first: Action, second: Action) -> Action {
  Action(
    first.hide || second.hide,
    first.hide_text || second.hide_text,
    first.hide_image || second.hide_image,
    first.recursive && first.hide || second.recursive && second.hide,
  )
}

pub type Reply {
  Reply(id: String, poster: String, quotes: List(String), action: Action)
}

pub fn hidden_replies(
  replies: List(Reply),
  recursive: Bool,
  same_poster: Bool,
) -> Set(String) {
  let direct = list.filter(replies, fn(reply) { reply.action.hide })
  let hidden = direct |> list.map(fn(reply) { reply.id }) |> set.from_list
  case recursive || same_poster {
    False -> hidden
    True -> expand(replies, hidden, recursive, same_poster)
  }
}

fn expand(replies: List(Reply), hidden, recursive, same_poster) {
  let posters = case same_poster {
    False -> set.new()
    True ->
      list.fold(replies, set.new(), fn(ids, reply) {
        case reply.poster != "" && set.contains(hidden, reply.id) {
          True -> set.insert(ids, reply.poster)
          False -> ids
        }
      })
  }
  let excluded =
    replies
    |> list.filter(fn(reply) { reply.action.hide && !reply.action.recursive })
    |> list.map(fn(reply) { reply.id })
    |> set.from_list
  let expanded =
    list.fold(replies, hidden, fn(current, reply) {
      let quoted =
        recursive
        && reply.quotes != []
        && list.all(reply.quotes, fn(id) {
          set.contains(current, id) && !set.contains(excluded, id)
        })
      case quoted || set.contains(posters, reply.poster) {
        True -> set.insert(current, reply.id)
        False -> current
      }
    })
  case set.size(expanded) == set.size(hidden) {
    True -> expanded
    False -> expand(replies, expanded, recursive, same_poster)
  }
}
