export function request(url, responseType = "arraybuffer") {
  return new Promise((resolve, reject) => {
    GM_xmlhttpRequest({
      method: "GET", url, anonymous: true, responseType,
      onload: response => response.status === 200
        ? resolve(response.response)
        : reject(Error("Download failed (HTTP " + response.status + ").")),
      onerror: () => reject(Error("Cannot download from " + new URL(url).hostname))
    })
  })
}

async function resource(url, digest) {
  const cache = await caches.open("silencer")
  const saved = await cache.match(url)
  const data = saved ? await saved.arrayBuffer() : await request(url)
  const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", data))
  if (Array.from(hash, b => b.toString(16).padStart(2, "0")).join("") !== digest) {
    await cache.delete(url)
    throw Error("Incorrect checksum for " + url)
  }
  if (!saved) await cache.put(url, new Response(data))
  return data
}

async function initialize() {
  const ort = await import("onnxruntime-web/wasm")
  const [wasm, model] = await Promise.all([
    resource("https://cdn.jsdelivr.net/npm/onnxruntime-web@1.31.1/dist/ort-wasm-simd-threaded.wasm",
      "4b884c203b0fa48d057be3332c65513ff85aa3c5bddd6946acc0fab7ecda001d"),
    resource("https://huggingface.co/Xenova/dinov2-small/resolve/c2bb04a51fab207c420665f1946016107bffc701/onnx/model_quantized.onnx",
      "3afdc8bc63b50558d6e5770f5b799bb82455c2311183a2de43803f343a29d917")
  ])
  ort.env.wasm.numThreads = 1
  ort.env.wasm.wasmBinary = wasm
  const session = await ort.InferenceSession.create(new Uint8Array(model))
  return async pixels => {
    const input = new ort.Tensor("float32", pixels, [1, 3, 224, 224])
    const output = await session.run({pixel_values: input})
    return Array.from(output.last_hidden_state.data.subarray(0, 384))
  }
}

function pixels(context, bitmap, x, y, side) {
  context.fillStyle = "#808080"
  context.fillRect(0, 0, 224, 224)
  context.drawImage(bitmap, x, y, side, side, 0, 0, 224, 224)
  const {data} = context.getImageData(0, 0, 224, 224)
  const plane = 224 * 224
  const values = new Float32Array(3 * plane)
  for (let i = 0; i < plane; i++) {
    values[i] = (data[4 * i] / 255 - 0.485) / 0.229
    values[plane + i] = (data[4 * i + 1] / 255 - 0.456) / 0.224
    values[2 * plane + i] = (data[4 * i + 2] / 255 - 0.406) / 0.225
  }
  return values
}

let encoder
let queue = Promise.resolve()

async function extract(url) {
  encoder ??= initialize()
  const encode = await encoder
  const data = url.origin === location.origin
    ? await fetch(url, {credentials: "omit"}).then(response => response.arrayBuffer())
    : await request(url.href)
  const bitmap = await createImageBitmap(new Blob([data]))
  const context = new OffscreenCanvas(224, 224).getContext("2d", {willReadFrequently: true})
  context.imageSmoothingQuality = "high"
  const {width, height} = bitmap
  const side = Math.min(width, height)
  const length = Math.max(width, height)
  const tiles = []
  try {
    for (let p = Math.floor(length % side / 2); p + side <= length; p += side) {
      tiles.push(await encode(pixels(context, bitmap, width > height ? p : 0, height > width ? p : 0, side)))
    }
  } finally {
    bitmap.close()
  }
  return tiles
}

export function classify(file, score, active) {
  const url = new URL(file.url, location.href)
  if (url.origin !== "https://i.4cdn.org" && url.origin !== location.origin) return file
  if (!/\.(?:png|jpe?g|gif|webp|bmp)$/i.test(url.pathname)) return file
  const key = "dinov2-small:" + file.md5
  const task = queue.then(async () => {
    if (!active()) return file
    let tiles = file.md5 && GM_getValue(key, null)
    if (!tiles) {
      tiles = await extract(url)
      if (file.md5) GM_setValue(key, tiles)
    }
    return {...file, scores: score(tiles)}
  })
  queue = task.catch(() => {})
  return task
}
