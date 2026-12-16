import browser
import gleam/javascript/array
import gleam/json.{type Json}
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import plinth/browser/document
import plinth/browser/element.{type Element}
import plinth/browser/location
import rules.{type Action, Reply}
import ui

pub type Post {
  Post(
    id: String,
    poster: String,
    quotes: List(String),
    text: String,
    thumbnail: String,
    container: Element,
    message: Element,
    files: List(Element),
    data: Json,
  )
}

pub type Filtered {
  Filtered(post: Post, actions: List(Action), total: Action, hidden: Bool)
}

pub type Thread {
  Thread(id: String, replies: List(Filtered))
}

pub fn filter(thread: Element, evaluate, recursive, same_poster) {
  let id =
    ui.attr(thread, "id")
    |> string.remove_prefix("thread_")
    |> string.remove_prefix("t")
  let replies =
    ui.all(thread, ".post.reply:not(.op)")
    |> list.filter_map(fn(node) {
      use message <- result.try(element.query_selector(
        node,
        ".postMessage, .body",
      ))
      use raw_id <- result.try(element.get_attribute(node, "id"))
      let post =
        browser.once(message, fn() { extract(node, message, raw_id, id) })
      let actions = evaluate(post.data) |> array.to_list
      Ok(Filtered(
        post,
        actions,
        list.fold(actions, rules.visible, rules.combine),
        False,
      ))
    })
  let hidden =
    replies
    |> list.map(fn(item) {
      Reply(item.post.id, item.post.poster, item.post.quotes, item.total)
    })
    |> rules.hidden_replies(recursive, same_poster)
  Thread(
    id,
    list.map(replies, fn(item) {
      Filtered(..item, hidden: set.contains(hidden, item.post.id))
    }),
  )
}

fn extract(node, message, raw_id, thread) {
  let id = raw_id |> string.remove_prefix("reply_") |> string.remove_prefix("p")
  let location = browser.location()
  let board =
    location.pathname(location)
    |> string.split("/")
    |> list.drop(1)
    |> list.first
    |> result.unwrap("")
  let #(text, urls) = browser.content(message)
  let quotes = ui.all(message, "a, .deadlink") |> list.filter_map(quote_id)
  let spoilers =
    ui.all(message, "s, .spoiler") |> list.map(element.text_content)
  let poster = case ui.attr(node, "data-poster-id") {
    "" ->
      case attribute(node, "[data-poster-id]", "data-poster-id") {
        "" ->
          content(node, ".poster_id, .poster-id, .posteruid")
          |> string.remove_prefix("(")
          |> string.remove_suffix(")")
          |> string.remove_prefix("ID:")
          |> string.trim
        id -> id
      }
    id -> id
  }
  let files = ui.all(node, ".file")
  let thumbnail = attribute(node, ".file img", "src")
  let data =
    json.object([
      #("site", json.string(location.origin(location))),
      #("board", json.string(board)),
      #("thread", json.string(thread)),
      #("id", json.string(id)),
      #("posterId", json.string(poster)),
      #("name", json.string(content(node, ".name"))),
      #("tripcode", json.string(content(node, ".postertrip, .trip"))),
      #("subject", json.string(content(node, ".subject"))),
      #("time", json.string(content(node, ".dateTime, time"))),
      #("text", json.string(text)),
      #("length", json.int(string.length(text))),
      #("quotes", json.array(quotes, json.string)),
      #("urls", json.array(array.to_list(urls), json.string)),
      #("spoilers", json.array(spoilers, json.string)),
      #("hasImage", json.bool(files != [])),
      #("files", json.array(files, file_data)),
      #("scores", json.object([])),
    ])
  let container =
    element.closest(node, ".replyContainer") |> result.unwrap(node)
  Post(id, poster, quotes, text, thumbnail, container, message, files, data)
}

fn file_data(file) {
  let hash = case ui.attr(file, "data-md5") {
    "" -> attribute(file, "[data-md5]", "data-md5")
    value -> value
  }
  json.object([
    #("name", json.string(content(file, ".fileText a, .fileinfo a"))),
    #("url", json.string(attribute(file, "a[href]", "href"))),
    #("thumbnail", json.string(attribute(file, "img", "src"))),
    #("md5", json.string(browser.digest(hash))),
    #("scores", json.object([])),
  ])
}

fn attribute(node, selector, name) {
  element.query_selector(node, selector)
  |> result.map(ui.attr(_, name))
  |> result.unwrap("")
}

fn content(node, selector) {
  element.query_selector(node, selector)
  |> result.map(element.text_content)
  |> result.unwrap("")
  |> string.trim
}

fn quote_id(link) {
  case element.text_content(link) {
    ">>" <> reference -> reference |> string.split(" ") |> list.first
    _ -> Error(Nil)
  }
}

const marker = "data-silencer-hidden"

fn hide(node, hidden) {
  case hidden {
    True -> element.set_attribute(node, marker, "")
    False -> element.remove_attribute(node, marker)
  }
}

pub fn restore() {
  ui.all(document.body(), "[" <> marker <> "]") |> list.each(hide(_, False))
  ui.all(document.body(), "[data-silencer-stub]") |> list.each(element.remove)
}

pub fn display(item: Filtered, stubs: Bool) {
  let post = item.post
  let stub = element.next_element_sibling(post.container)
  let existing = case stub {
    Ok(button) -> element.matches(button, "[data-silencer-stub]")
    _ -> False
  }
  let use_stub = stubs && item.hidden
  case use_stub, existing, stub {
    True, False, _ -> {
      let button = document.create_element("button")
      element.set_attribute(button, "data-silencer-stub", "")
      let _ =
        element.insert_adjacent_element(
          post.container,
          element.AfterEnd,
          button,
        )
      let label = "Show reply " <> post.id
      element.set_text_content(button, label)
      element.set_attribute(button, "aria-expanded", "false")
      ui.listen(button, "click", fn() {
        let opening = ui.attr(button, "aria-expanded") == "false"
        hide(post.container, !opening)
        element.set_attribute(button, "aria-expanded", case opening {
          True -> "true"
          False -> "false"
        })
        element.set_text_content(button, case opening {
          True -> "Hide reply " <> post.id
          False -> label
        })
      })
      hide(post.container, True)
    }
    True, True, _ -> Nil
    False, _, _ -> {
      case existing, stub {
        True, Ok(button) -> element.remove(button)
        _, _ -> Nil
      }
      hide(post.container, item.hidden)
    }
  }
  hide(post.message, !item.hidden && item.total.hide_text)
  list.each(post.files, hide(_, !item.hidden && item.total.hide_image))
}
