import gleam/javascript/array
import gleam/list
import gleam/result
import plinth/browser/document
import plinth/browser/element.{type Element}

pub fn add(parent: Element, tag: String, class: String) {
  let node = document.create_element(tag)
  case class {
    "" -> Nil
    _ -> element.set_attribute(node, "class", class)
  }
  element.append_child(parent, node)
  node
}

pub fn text(parent, tag, content) {
  let node = add(parent, tag, "")
  element.set_text_content(node, content)
  node
}

pub fn clear(node) {
  element.set_text_content(node, "")
}

pub fn attr(node, name) {
  element.get_attribute(node, name) |> result.unwrap("")
}

pub fn find(node, selector) {
  let assert Ok(child) = element.query_selector(node, selector)
  child
}

pub fn all(node, selector) {
  element.query_selector_all(node, selector) |> array.to_list
}

pub fn listen(node, event, callback) {
  let _ = element.add_event_listener(node, event, fn(_) { callback() })
  Nil
}

pub fn button(parent, label, callback) {
  let button = text(parent, "button", label)
  element.set_attribute(button, "type", "button")
  listen(button, "click", callback)
  button
}

pub fn input(parent, kind, label, value) {
  let node = add(parent, "input", "")
  element.set_attribute(node, "type", kind)
  element.set_attribute(node, "aria-label", label)
  element.set_value(node, value)
  node
}

pub fn checkbox(parent, label, checked) {
  let wrapper = add(parent, "label", "check")
  let node = input(wrapper, "checkbox", label, "")
  case checked {
    True -> element.set_attribute(node, "checked", "")
    False -> Nil
  }
  text(wrapper, "span", label)
  node
}

pub fn select(parent, label, options: List(#(String, String)), current) {
  let node = add(parent, "select", "")
  element.set_attribute(node, "aria-label", label)
  list.each(options, fn(option) {
    let child = text(node, "option", option.1)
    element.set_attribute(child, "value", option.0)
  })
  element.set_value(node, current)
  node
}

pub fn value(node) {
  element.value(node) |> result.unwrap("")
}

pub fn field(node, selector) {
  find(node, selector) |> value
}

pub fn show(node, visible) {
  case visible {
    True -> element.remove_attribute(node, "hidden")
    False -> element.set_attribute(node, "hidden", "")
  }
}
