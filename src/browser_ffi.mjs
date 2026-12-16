import { Result$Ok, Result$Error } from "./gleam.mjs"
import { Action } from "./rules.mjs"
import { classify, request } from "./image_ffi.mjs"

export const read = (key, initial) => GM_getValue(key, initial)
export const write = (key, value) => GM_setValue(key, value)
export const location = () => window.location
export const confirm = message => window.confirm(message)

export function content(message) {
  const copy = message.cloneNode(true)
  for (const br of copy.querySelectorAll("br")) br.replaceWith("\n")
  const text = copy.textContent
  for (const link of copy.querySelectorAll("a[href]")) {
    if (/^https?:\/\//i.test(link.getAttribute("href")) && !link.textContent.startsWith(">>")) {
      link.replaceWith(" " + link.href + " ")
    }
  }
  return [text, copy.textContent.match(/\b(?:https?:\/\/|www\.)[^\s<>"']+/gi) || []]
}

export function digest(value) {
  if (/^[a-f0-9]{32}$/i.test(value)) return value.toLowerCase()
  if (!/^[a-z0-9+/]{22}(?:==)?$/i.test(value)) return ""
  return Array.from(atob(value), c => c.charCodeAt(0).toString(16).padStart(2, "0")).join("")
}

const posts = new WeakMap()
export function once(post, extract) {
  if (!posts.has(post)) posts.set(post, extract())
  return posts.get(post)
}

let observer
let refreshPage
export function observe(root, refresh) {
  observer?.disconnect()
  refreshPage = refresh
  observer = new MutationObserver(records => {
    if (records.some(record => [...record.addedNodes, ...record.removedNodes].some(
      node => node.nodeType === 1 && !node.hasAttribute("data-silencer-stub")
    ))) refresh()
  })
  observer.observe(root, { childList: true, subtree: true })
}

export function prepare(rules, compiled = new Map()) {
  const comparisons = {
    ">": (a, b) => a > b, ">=": (a, b) => a >= b, "=": (a, b) => a === b,
    "<": (a, b) => a < b, "<=": (a, b) => a <= b, "!=": (a, b) => a !== b
  }
  function criterion(c) {
    if (c.type === "group") {
      if (!["all", "any"].includes(c.operator)) throw Error("Invalid group operator.")
      if (!c.children.length) throw Error("Add a criterion to each group.")
      const children = c.children.map(criterion)
      return context => {
        const results = children.map(check => check(context))
        const matched = c.operator === "all" ? results.every(r => r.matched) : results.some(r => r.matched)
        return { matched, actions: matched ? results.flatMap(r => r.actions) : [] }
      }
    }
    const signature = JSON.stringify(c)
    if (compiled.has(signature)) return compiled.get(signature)
    let test
    if (c.type === "count") {
      if (!["urls", "quotes", "length", "files", "spoilers"].includes(c.field)) throw Error("Invalid count field.")
      if (!Object.hasOwn(comparisons, c.comparison) || c.value < 0) throw Error("Invalid comparison.")
      test = ({message}) => comparisons[c.comparison](c.field === "length" ? message.length : message[c.field].length, c.value)
    } else if (c.type === "regex") {
      if (!["text", "md5"].includes(c.field)) throw Error("Invalid regex field.")
      if (!c.patterns.length || c.patterns.some(p => !p.trim())) throw Error("Enter a regular expression.")
      if (!/^[imsux]*$/.test(c.flags)) throw Error("Use only i, m, s, u or x flags.")
      const patterns = c.patterns.map(pattern => {
        if (c.flags.includes("x")) pattern = pattern.replace(/\\.|\[(?:\\.|[^\]\\])*\]|\s+/gs, s => s.trim() ? s : "")
        return new RegExp(pattern, c.flags.replace("x", ""))
      })
      test = ({message, memo}) => {
        const check = value => patterns.some(p => p.test(value))
        const found = c.field === "md5"
          ? message.files.some(file => file.md5 && memo(file.md5, signature, () => check(file.md5)))
          : check(message.text)
        return found !== c.negate
      }
    } else if (c.type === "script") {
      const source = c.source.trim().replace(/;$/, "")
      const create = Function('"use strict"; return (' + source + '\n)')
      let run
      test = ({message, results}) => {
        run ??= create()
        if (typeof run !== "function") throw Error("Enter a JavaScript function.")
        const result = run(structuredClone({ ...message, results }))
        if (typeof result === "boolean") return result
        if (!result || typeof result !== "object" || result.then) throw Error("Return a boolean or an action object.")
        const {hide, hideText, hideImage, recursive} = result
        if (result.matched === false) return false
        if (hide || hideText || hideImage) return {hide: !!hide, hideText: !!hideText, hideImage: !!hideImage, recursive: recursive !== false}
        return result.matched === true
      }
    } else {
      if (!c.label || c.confidence < 0 || c.confidence > 100) throw Error("Select a model and a confidence from 0 to 100.")
      test = ({message, memo}) => {
        const check = item => {
          const score = item.scores?.[c.label]
          return Number.isFinite(score) && memo(item.md5 || "", signature + score, () => score >= c.confidence)
        }
        return c.type === "image" ? message.files.some(check) : check(message)
      }
    }
    const evaluate = context => {
      const key = c.type === "script"
        ? signature + JSON.stringify([context.results, context.message.files?.map(file => file.scores)])
        : signature
      const value = c.type === "image" || c.type === "text" ? test(context) : context.memo("", key, () => test(context))
      const actions = typeof value === "object" ? [value] : []
      const matched = !!value
      context.results.push({type: c.type, matched, action: actions[0] || null})
      return { matched, actions }
    }
    compiled.set(signature, evaluate)
    return evaluate
  }
  function merge(actions) {
    return {
      hide: actions.some(a => a.hide), hideText: actions.some(a => a.hideText),
      hideImage: actions.some(a => a.hideImage), recursive: actions.some(a => a.hide && a.recursive)
    }
  }
  const checks = rules.map(rule => {
    if (!rule.name.trim() || rule.group.type !== "group" || !["hide", "hideImage", "hideText"].includes(rule.action)) throw Error("Invalid rule name, group or action.")
    const group = criterion(rule.group)
    if (!rule.enabled) return () => ({})
    return (message, memo) => {
      const {matched, actions} = group({message, memo, results: []})
      if (!matched) return {}
      const action = actions.length ? merge(actions) : {[rule.action]: true, recursive: true}
      action.recursive &&= rule.recursive
      return action
    }
  })
  return (message, memo = (_, __, check) => check(), report) => {
    const actions = checks.map((check, index) => {
      try { return check(message, memo) }
      catch (error) {
        if (!report) throw error
        report(rules[index].name + ": " + error)
        return {}
      }
    })
    return report ? actions : merge(actions)
  }
}

const records = new Map()
const identifiers = new Map()
const compiled = new Map()

export function compile(rules, report, classifier) {
  try {
    const run = prepare(rules, compiled)
    const evaluated = new WeakMap()
    function evaluate(message) {
      const post = "reply:" + [message.site, message.board, message.thread, message.id].join("/")
      const changed = new Set()
      function record(key) {
        if (!records.has(key)) {
          const saved = read(key, null)
          if (!saved) changed.add(key)
          records.set(key, saved || {})
        }
        return records.get(key)
      }
      for (const file of message.files) if (file.md5) record("image:" + file.md5)
      function memo(md5, signature, check) {
        const key = md5 ? "image:" + md5 : post
        const data = record(key)
        if (!identifiers.has(signature)) {
          const name = "criterion:" + signature
          let id = read(name, "")
          if (!id) {
            id = Array.from(crypto.getRandomValues(new Uint32Array(3))).join("-")
            write(name, id)
          }
          identifiers.set(signature, id)
        }
        const id = identifiers.get(signature)
        if (!Object.hasOwn(data, id)) {
          data[id] = check()
          changed.add(key)
        }
        return data[id]
      }
      const actions = run(message, memo, report)
      for (const key of changed) write(key, records.get(key))
      return actions.map(a => new Action(!!a.hide, !!a.hideText, !!a.hideImage, !!a.recursive))
    }
    return Result$Ok(message => {
      if (evaluated.has(message)) return evaluated.get(message)
      evaluated.set(message, evaluate(message))
      const score = classifier[0]
      if (score && message.files.length) {
        const current = observer
        const active = () => observer === current
        Promise.all(message.files.map(file => classify(file, score, active))).then(files => {
          if (!active() || files.every((file, i) => file === message.files[i])) return
          evaluated.set(message, evaluate({...message, files}))
          refreshPage()
        }).catch(error => { if (active()) report(String(error)) })
      }
      return evaluated.get(message)
    })
  } catch (error) {
    return Result$Error(String(error))
  }
}

export function download(rules, name) {
  const source = "function silencer(message) {\n  const rules = " + JSON.stringify(rules, null, 2)
    + ";\n  return (" + prepare.toString() + ")(rules)(message);\n}\n"
  const link = document.createElement("a")
  link.download = name + ".js"
  link.href = URL.createObjectURL(new Blob([source], {type: "text/javascript"}))
  link.click()
  setTimeout(() => URL.revokeObjectURL(link.href), 1000)
}

export function upload(extension, receive, report) {
  const input = document.createElement("input")
  input.type = "file"
  input.accept = extension
  input.onchange = async () => {
    try {
      const file = input.files[0]
      receive(file.name, await file.text())
    } catch (error) { report(String(error)) }
  }
  input.click()
}

export function fetch_model(source, receive, report) {
  import_model(source).then(receive).catch(error => report(error.message))
}

async function import_model(source) {
  const url = URL.parse(source)
  if (!url || url.protocol !== "https:" || url.username || url.password) {
    throw Error("Enter an HTTPS model URL.")
  }
  if (url.origin === "https://github.com") {
    const page = url.pathname.match(/^(\/[^/]+\/[^/]+\/releases)(?:\/(latest|tag\/(.+?)))?\/?$/)
    if (page) {
      const [, releases, , tag] = page
      url.pathname = tag
        ? releases + "/download/" + tag + "/silencer-model.json"
        : releases + "/latest/download/silencer-model.json"
      url.search = ""
    }
    return request(url.href, "text")
  }
  const response = await fetch(url, {credentials: "omit"})
  if (!response.ok) throw Error("Download failed (HTTP " + response.status + ").")
  return response.text()
}

