import gleam/javascript/array.{type Array}
import gleam/json.{type Json}
import gleam/option.{type Option}
import plinth/browser/element.{type Element}
import plinth/browser/location.{type Location}
import rules.{type Action}

@external(javascript, "./browser_ffi.mjs", "read")
pub fn read(key: String, initial: a) -> a

@external(javascript, "./browser_ffi.mjs", "write")
pub fn write(key: String, value: a) -> Nil

@external(javascript, "./browser_ffi.mjs", "observe")
pub fn observe(root: Element, refresh: fn() -> Nil) -> Nil

@external(javascript, "./browser_ffi.mjs", "once")
pub fn once(post: Element, read: fn() -> a) -> a

@external(javascript, "./browser_ffi.mjs", "compile")
pub fn compile(
  rules: Json,
  report: fn(String) -> Nil,
  classifier: Option(fn(Array(Array(Float))) -> Json),
) -> Result(fn(Json) -> Array(Action), String)

@external(javascript, "./browser_ffi.mjs", "download")
pub fn download(rules: Json, name: String) -> Nil

@external(javascript, "./browser_ffi.mjs", "upload")
pub fn upload(
  extension: String,
  receive: fn(String, String) -> Nil,
  report: fn(String) -> Nil,
) -> Nil

@external(javascript, "./browser_ffi.mjs", "fetch_model")
pub fn fetch_model(
  url: String,
  receive: fn(String) -> Nil,
  report: fn(String) -> Nil,
) -> Nil

@external(javascript, "./browser_ffi.mjs", "content")
pub fn content(message: Element) -> #(String, Array(String))

@external(javascript, "./browser_ffi.mjs", "location")
pub fn location() -> Location

@external(javascript, "./browser_ffi.mjs", "confirm")
pub fn confirm(message: String) -> Bool

@external(javascript, "./browser_ffi.mjs", "digest")
pub fn digest(value: String) -> String
