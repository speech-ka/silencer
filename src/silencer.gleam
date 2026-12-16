import panel
import plinth/browser/document
import plinth/browser/element

pub fn main() {
  case document.query_selector(".thread .post.op, .thread .post.reply") {
    Ok(_) -> {
      let style = document.create_element("style")
      element.set_text_content(
        style,
        "
        [data-silencer-hidden] { display: none !important }
        [data-silencer-stub] { display: block; clear: both; cursor: pointer; margin: 4px 0;
          font: 12px system-ui; color: inherit; background: transparent;
          border: 1px solid currentColor; border-radius: 4px; padding: 3px 8px }
      ",
      )
      element.append_child(document.body(), style)
      panel.install()
    }
    Error(_) -> Nil
  }
}
