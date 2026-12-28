///|
/// Git 提供两组相对于祖先的零上下文改动。这里按区间重叠划分三方可操作代码块。@author liy
#derive(@json.FromJson, ToJson)
struct ConflictFile {
  path : String
  version : String
  ancestor : String
  left : String
  right : String
  working : String
  leftName : String
  rightName : String
  remoteSource : Bool
  leftId : String
  baseId : String
  rightId : String
  leftExists : Bool
  rightExists : Bool
  baseExists : Bool
  present : Bool
  text : Bool
  marked : Bool
  bom : Bool
  eol : String
  note : String
  draft : String
  leftEdits : Array[Array[Int32]]
  rightEdits : Array[Array[Int32]]
}

///|
using @gitcore {type MergeBlock, merge_blocks}
