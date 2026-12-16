import browser
import definition.{type Rule, Count, Group, Rule}
import editor
import gleam/int
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import inference
import plinth/browser/document
import plinth/browser/element.{type Element}
import plinth/browser/event
import plinth/browser/shadow
import post.{type Filtered, type Thread}
import ui

type Panel {
  Panel(
    root: Element,
    main: Element,
    list: Element,
    edit: Element,
    status: Element,
    paused: Element,
    recursive: Element,
    same_poster: Element,
    stubs: Element,
    thread: Element,
    preview: Element,
  )
}

pub fn install() {
  let host = document.create_element("div")
  let shadow = shadow.attach_shadow(host, shadow.Closed)
  let root = document.create_element("details")
  shadow.append_child(shadow, root)
  element.append_child(document.body(), host)
  list.each(["keydown", "keypress", "keyup"], fn(name) {
    let _ = element.add_event_listener(root, name, event.stop_propagation)
    Nil
  })
  ui.text(root, "style", style)
  ui.text(root, "summary", "Silencer")
  let body = ui.add(root, "div", "body")
  let main = ui.add(body, "section", "")
  let header = ui.add(main, "div", "row")
  let paused = ui.checkbox(header, "Pause on this page", False)
  let thread = ui.select(header, "Thread", [], "")
  let preview = preview_box(main)
  let title = ui.add(main, "div", "row")
  ui.text(title, "h2", "Rules")
  let cards = ui.add(main, "div", "cards")
  let settings = ui.add(main, "div", "settings")
  let recursive =
    ui.checkbox(
      settings,
      "Hide replies that quote only hidden replies",
      browser.read("recursive", True),
    )
  let same_poster =
    ui.checkbox(
      settings,
      "Hide other replies with the same poster ID in this thread",
      browser.read("samePoster", False),
    )
  let stubs =
    ui.checkbox(
      settings,
      "Leave expandable stubs",
      browser.read("stubs", False),
    )
  let transfer = ui.add(main, "div", "row")
  let edit = ui.add(body, "section", "")
  let status = ui.add(body, "output", "")
  element.set_attribute(status, "role", "status")
  let panel =
    Panel(
      root,
      main,
      cards,
      edit,
      status,
      paused,
      recursive,
      same_poster,
      stubs,
      thread,
      preview,
    )
  ui.button(title, "+ Add rule", fn() {
    let rules = saved()
    let rule =
      Rule("", True, "hide", True, Group("all", [Count("length", ">", 100)]))
    edit_rule(panel, rules, list.length(rules), rule)
  })
  |> element.set_attribute("class", "primary")
  ui.button(transfer, "Import rule", fn() { import_rules(panel, False) })
  ui.button(transfer, "Import set", fn() { import_rules(panel, True) })
  ui.button(transfer, "Export set", fn() {
    browser.download(definition.encode(saved()), "silencer-rules")
  })
  ui.button(transfer, "Import models", fn() {
    browser.upload(
      ".json",
      fn(_, source) { import_models(panel, source) },
      report(panel, _),
    )
  })
  let remote = ui.add(main, "div", "row")
  let model_url = ui.input(remote, "url", "Model URL", "")
  element.set_attribute(model_url, "placeholder", "Model URL")
  ui.button(remote, "Import from URL", fn() {
    browser.fetch_model(
      ui.value(model_url) |> string.trim,
      import_models(panel, _),
      report(panel, _),
    )
  })
  list.each(
    [#(recursive, "recursive"), #(same_poster, "samePoster"), #(stubs, "stubs")],
    fn(pair) {
      let #(node, key) = pair
      ui.listen(node, "change", fn() {
        browser.write(key, element.get_checked(node))
        activate(panel, saved())
      })
    },
  )
  ui.listen(paused, "change", fn() { activate(panel, saved()) })
  ui.listen(thread, "change", fn() { activate(panel, saved()) })
  activate(panel, saved())
}

fn saved() {
  case definition.parse(browser.read("rules", "")) {
    Ok(rules) -> rules
    Error(_) ->
      definition.defaults(
        browser.read("length", True),
        browser.read("limit", 200),
        browser.read("source", ""),
      )
  }
}

fn report(panel: Panel, message) {
  element.set_text_content(panel.status, message)
  element.set_attribute(panel.root, "open", "")
}

fn activate(panel: Panel, rules: List(Rule)) {
  let data = definition.encode(rules)
  let classifier = inference.classifier(rules, browser.read("models", ""))
  case browser.compile(data, report(panel, _), classifier) {
    Error(error) -> report(panel, error)
    Ok(evaluate) -> {
      let serialized = json.to_string(data)
      case browser.read("rules", "") != serialized {
        True -> browser.write("rules", serialized)
        False -> Nil
      }
      close_editor(panel)
      ui.clear(panel.list)
      let boxes =
        list.index_map(rules, fn(rule, index) {
          card(panel, rules, rule, index)
        })
      let refresh = fn() {
        case element.get_checked(panel.paused) {
          True -> {
            post.restore()
            update_preview(panel.preview, [])
            list.each(boxes, update_preview(_, []))
          }
          False -> {
            let threads =
              ui.all(document.body(), ".thread")
              |> list.map(fn(thread) {
                post.filter(
                  thread,
                  evaluate,
                  element.get_checked(panel.recursive),
                  element.get_checked(panel.same_poster),
                )
              })
            let stubs = element.get_checked(panel.stubs)
            list.each(threads, fn(thread) {
              list.each(thread.replies, post.display(_, stubs))
            })
            previews(panel, boxes, threads)
          }
        }
      }
      let board =
        document.query_selector(".board, form[name='postcontrols']")
        |> result.unwrap(document.body())
      browser.observe(board, refresh)
      refresh()
    }
  }
}

fn card(panel: Panel, rules, rule: Rule, index) {
  let card = ui.add(panel.list, "section", "card")
  let header = ui.add(card, "div", "row")
  let enabled = ui.checkbox(header, rule.name, rule.enabled)
  ui.listen(enabled, "change", fn() {
    let changed = Rule(..rule, enabled: element.get_checked(enabled))
    activate(panel, replace(rules, index, [changed]))
  })
  ui.button(header, "Edit", fn() { edit_rule(panel, rules, index, rule) })
  ui.button(header, "Export", fn() {
    browser.download(definition.encode([rule]), rule.name)
  })
  ui.button(header, "Delete", fn() {
    case browser.confirm("Delete the rule “" <> rule.name <> "”?") {
      True -> activate(panel, replace(rules, index, []))
      False -> Nil
    }
  })
  preview_box(card)
}

fn replace(rules, index, replacement) {
  let #(before, after) = list.split(rules, index)
  list.flatten([before, replacement, list.drop(after, 1)])
}

fn close_editor(panel: Panel) {
  ui.clear(panel.edit)
  ui.show(panel.main, True)
  ui.clear(panel.status)
}

fn edit_rule(panel: Panel, rules, index, rule) {
  ui.show(panel.main, False)
  ui.clear(panel.status)
  editor.open(
    panel.edit,
    rule,
    fn(changed) { activate(panel, replace(rules, index, [changed])) },
    fn() { close_editor(panel) },
  )
}

fn import_rules(panel, whole) {
  let receive = fn(name, data) {
    case definition.from_javascript(name, data, whole) {
      Error(_) -> report(panel, "Invalid Silencer rule file.")
      Ok(rules) ->
        case whole, rules {
          False, [rule] -> {
            let current = saved()
            edit_rule(panel, current, list.length(current), rule)
            report(
              panel,
              "Review this rule before saving. Only use trusted scripts.",
            )
          }
          False, _ -> report(panel, "Use Import set for multiple rules.")
          True, _ -> {
            case
              browser.confirm(
                "Replace all rules? Imported JavaScript can run immediately. Only accept a trusted file.",
              )
            {
              True -> activate(panel, rules)
              False -> Nil
            }
          }
        }
    }
  }
  browser.upload(".js", receive, report(panel, _))
}

fn import_models(panel, source) {
  case inference.load(source) {
    Error(_) -> report(panel, "The data is not a Silencer model file.")
    Ok(model) -> {
      let #(images, texts) = inference.labels(model)
      let merged = case inference.load(browser.read("models", "")) {
        Ok(current) -> inference.merge(current, model)
        Error(_) -> model
      }
      let #(all_images, all_texts) = inference.labels(merged)
      browser.write("models", inference.serialize(merged))
      browser.write("labels:image", string.join(all_images, "\n"))
      browser.write("labels:text", string.join(all_texts, "\n"))
      activate(panel, saved())
      report(
        panel,
        "Imported "
          <> int.to_string(list.length(images))
          <> " image and "
          <> int.to_string(list.length(texts))
          <> " text profiles. Text inference is inactive.",
      )
    }
  }
}

fn preview_box(parent) {
  let box = ui.add(parent, "details", "preview")
  ui.text(box, "summary", "")
  ui.add(box, "div", "samples")
  box
}

fn previews(panel: Panel, boxes, threads: List(Thread)) {
  let selected = ui.value(panel.thread)
  ui.clear(panel.thread)
  ui.show(panel.thread, list.length(threads) > 1)
  list.each(threads, fn(thread) {
    let option = ui.text(panel.thread, "option", "Thread " <> thread.id)
    element.set_attribute(option, "value", thread.id)
    case thread.id == selected {
      True -> element.set_attribute(option, "selected", "")
      False -> Nil
    }
  })
  let replies =
    threads
    |> list.find(fn(thread) { thread.id == ui.value(panel.thread) })
    |> result.map(fn(thread) { thread.replies })
    |> result.unwrap([])
  let affected =
    list.filter(replies, fn(reply) {
      reply.hidden
      || reply.total.hide_text
      || reply.total.hide_image
      && reply.post.files != []
    })
  update_preview(panel.preview, affected)
  let _ =
    list.index_map(boxes, fn(box, index) {
      let matches =
        list.filter(affected, fn(reply) {
          let assert Ok(action) =
            reply.actions |> list.drop(index) |> list.first
          action.hide
          || action.hide_text
          || action.hide_image
          && reply.post.files != []
        })
      update_preview(box, matches)
    })
  Nil
}

fn update_preview(box, replies: List(Filtered)) {
  let count = list.length(replies)
  let label = case element.matches(box, ".card > .preview"), count {
    True, 1 -> "1 direct match"
    True, _ -> int.to_string(count) <> " direct matches"
    False, 1 -> "1 affected reply"
    False, _ -> int.to_string(count) <> " affected replies"
  }
  element.set_text_content(ui.find(box, "summary"), label)
  let samples = ui.find(box, ".samples")
  ui.clear(samples)
  list.each(replies, fn(item) {
    let row = ui.add(samples, "div", "sample")
    let post = item.post
    case post.thumbnail {
      "" -> Nil
      url -> {
        let image = ui.add(row, "img", "")
        element.set_attribute(image, "loading", "lazy")
        element.set_attribute(image, "src", url)
      }
    }
    let content = ui.add(row, "div", "")
    ui.text(content, "strong", "No. " <> post.id)
    ui.text(content, "p", string.slice(post.text, 0, 180))
  })
}

const style =
  "
:host { all: initial; position: fixed; right: 12px; bottom: 12px; z-index: 2147483647;
  font: 14px/1.4 system-ui, sans-serif; color: #20344a; }
* { box-sizing: border-box }
[hidden], output:empty { display: none !important }
details { background: white }
:host > details { border: 1px solid #9daec0; border-radius: 8px;
  box-shadow: 0 4px 20px #13223433; overflow: hidden }
summary { cursor: pointer; font-weight: 600; padding: 8px 13px; background: #203952; color: white }
.body { padding: 16px; width: min(510px, 100vw - 28px); max-height: calc(100dvh - 72px); overflow: auto }
section, form, .cards, .settings, .entries, .group, .criterion, .patterns { display: grid; min-width: 0; gap: 10px }
section { gap: 14px }
h2 { font-size: 16px; margin: 0 auto 0 0 }
.row, .fields, .check { display: flex; align-items: center; flex-wrap: wrap; gap: 6px; min-width: 0 }
.check { gap: 7px; cursor: pointer; flex-wrap: nowrap; overflow-wrap: anywhere }
.row > label, .row > select:first-child { margin-right: auto }
.row > label { flex: 1 }
input, select, textarea, button { border: 1px solid #bccbda; color: inherit; background: white;
  font: inherit; padding: 5px 8px; border-radius: 5px; min-width: 0; max-width: 100% }
input[type=checkbox] { margin: 0; width: 16px; height: 16px; accent-color: #176790; flex-shrink: 0 }
input[type=number], input[aria-label=Flags] { width: 78px }
button { cursor: pointer; font-size: 13px; font-weight: 500; background: #f5f8fb }
button:hover { background: #e4eef8 }
button.primary { color: white; background: #155f86; border-color: #155f86 }
.card, .group, .criterion { border: 1px solid #cfdae4; border-radius: 6px; padding: 10px; background: white }
.card { gap: 5px }
.group { background: #f2f6fa; border-left: 3px solid #6597b4 }
.settings { border-top: 1px solid #dce4ec; padding-top: 12px }
textarea { font: 12px/1.45 monospace; resize: vertical; width: 100%; min-height: 54px }
.script { height: 330px }
.patterns { width: 100% }
.pattern { flex: 1 1 150px }
small { color: #52667b; font-size: 12px; display: block; width: 100% }
output { display: block; margin-top: 10px; color: #884018; overflow-wrap: anywhere }
.preview summary { background: none; color: #185e83; padding: 0; font-size: 13px }
.samples { max-height: 180px; overflow: auto }
.sample { display: flex; gap: 8px; padding: 7px 0; border-bottom: 1px solid #dce4ec; font-size: 12px }
.sample img { width: 42px; height: 42px; object-fit: contain }
.sample p { margin: 0; overflow-wrap: anywhere; white-space: pre-wrap }
"
