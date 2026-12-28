///|
/// 批量预填仅生成本机草稿。每次只比较一个文件，取消后不再读取后续文件。@author liy
extern "js" fn prepared_draft(version : String, pieces : String) -> String =
  #| (version, pieces) => window.diffpineMerge.prepare(version, JSON.parse(pieces))

///|
struct DraftBatch {
  mut run : Int32
  mut files : Int32
  mut blocks : Int32
  mut skipped : Int32
  created : Map[String, String]
}

///|
let draft_batch : DraftBatch = {
  run: 0,
  files: 0,
  blocks: 0,
  skipped: 0,
  created: {},
}

///|
fn draft_title(path : String) -> String {
  let label = draft_batch.created.get_or_default(path, "")
  if label == "" {
    dirname(path)
  } else {
    label + " · " + dirname(path)
  }
}

///|
fn confirm_prepare() -> Unit {
  let footer = button("conflicts", "", "取消", "", cls="outlined") +
    button("prepare-now", "merge", "生成草稿", "", cls="primary")
  modal(
    "prepare-info",
    "批量预填简单冲突",
    "<p>逐个检查待解决文件。对同一块中互不重叠的修改生成合并建议，并一同合入该文件的非冲突改动。</p><p class='subtle'>保留已有草稿，跳过二进制文件、删除冲突和无法判断的改动。结果只保存到本机，仍需逐个核对并应用。</p>",
    footer~,
  )
}

///|
fn prepare_next(files : Array[Change], index : Int32, run : Int32) -> Unit {
  let active = fn() { app.dialog == "prepare-queue" && draft_batch.run == run }
  if !active() {
    return
  }
  if index >= files.length() {
    merge_queue()
    toast(
      "已为 \{draft_batch.files} 个文件预填 \{draft_batch.blocks} 处简单冲突。跳过 \{draft_batch.skipped} 个文件，工作区和索引未改动。",
    )
    return
  }
  let path = files[index].path
  put("batch-file", "\{index + 1} / \{files.length()}　\{h(path)}")
  let skip = fn() {
    if active() {
      draft_batch.skipped += 1
      prepare_next(files, index + 1, run)
    }
  }
  request(
    "conflict",
    { "path": Json(path) },
    fn(file : ConflictFile) {
      if !active() {
        return
      }
      if !file.text ||
        !file.baseExists ||
        !file.leftExists ||
        !file.rightExists ||
        file.draft != "" {
        if file.draft != "" {
          draft_batch.created[path] = "已有草稿"
        }
        skip()
        return
      }
      let blocks = compare_file(file)
      let count = blocks.filter(g => g.suggestion != "").length()
      if count == 0 {
        skip()
        return
      }
      let content = prepared_draft(file.version, Json(blocks).stringify())
      request(
        "saveDraft",
        {
          "path": Json(path),
          "version": Json(file.version),
          "message": Json(content),
          "kind": "prepare",
        },
        fn(_ : DraftSaved) {
          if !active() {
            return
          }
          draft_batch.created[path] = "已预填 \{count} 处"
          draft_batch.files += 1
          draft_batch.blocks += count
          prepare_next(files, index + 1, run)
        },
        fail=fn(msg) {
          if active() {
            merge_queue()
            report(msg)
          }
        },
      )
    },
    fail=fn(msg) {
      if !active() {
        return
      }
      if msg.contains("符号链接") ||
        msg.contains("子模块") ||
        msg.contains("链接文件") {
        skip()
      } else {
        merge_queue()
        report(msg)
      }
    },
  )
}

///|
fn start_prepare() -> Unit {
  draft_batch.run += 1
  draft_batch.files = 0
  draft_batch.blocks = 0
  draft_batch.skipped = 0
  modal(
    "prepare-queue",
    "正在比较待解决文件",
    "<div id='batch-file' class='truncate'></div><p class='subtle'>可以随时停止，已写好的草稿会保留。</p>",
    footer=button("conflicts", "", "停止预填", "", cls="outlined"),
  )
  prepare_next(make_tree(conflicts(), {}).ordered(), 0, draft_batch.run)
}
