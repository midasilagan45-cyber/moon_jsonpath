///|
/// RFC 9535 §2.4.1 Type System for Function Extensions.
#derive(Eq, Debug)
pub(all) enum FuncType {
  ValueType
  LogicalType
  NodesType
}

///|
/// Runtime values passed to and returned from RFC 9535 function extensions.
/// `Value(None)` represents the RFC 9535 special value `Nothing`.
#derive(Eq, Debug)
pub(all) enum FuncValue {
  Value(Json?)
  Logical(Bool)
  Nodes(Array[Node])
}

///|
/// Specification of a registered JSONPath function extension.
pub struct FuncSpec {
  param_types : Array[FuncType]
  return_type : FuncType
  invoke : (Array[FuncValue]) -> FuncValue
  // Immutable identity of the actual default implementation, not its name.
  priv standard_count : Bool
}

///|
// Guard host callback boundaries after argument evaluation. A runtime
// registry can differ from the parsing registry, and its public parameter
// array can be modified by an earlier callback. Nothing is still a valid
// ValueType value; a mismatched type is not passed to the host.
#inline
fn func_value_has_type(value : FuncValue, expected : FuncType) -> Bool {
  match (value, expected) {
    (Value(_), ValueType) | (Logical(_), LogicalType) | (Nodes(_), NodesType) =>
      true
    _ => false
  }
}

///|
fn invoke_checked(spec : FuncSpec, values : Array[FuncValue]) -> FuncValue {
  let len = values.length()
  if spec.param_types.length() != len {
    return FuncValue::Value(None)
  }
  for i in 0..<len {
    if !func_value_has_type(values[i], spec.param_types[i]) {
      return FuncValue::Value(None)
    }
  }
  invoke_result_checked(spec, values)
}

///|
#inline
fn invoke_result_checked(
  spec : FuncSpec,
  values : Array[FuncValue],
) -> FuncValue {
  let result = (spec.invoke)(values)
  if func_value_has_type(result, spec.return_type) {
    result
  } else {
    FuncValue::Value(None)
  }
}

///|
/// Registry holding the 5 RFC 9535 built-in functions plus any user-defined custom extensions.
pub struct FuncRegistry {
  funcs : Map[String, FuncSpec]
}

///|
// The existing direct Char loop is competitive on JS; the current SDK's
// char_length uses a faster long-string path on Native/Wasm.
#cfg(target="js")
#inline
fn jsonpath_scalar_length(s : String) -> Int32 {
  let mut count = 0
  for _c in s {
    count += 1
  }
  count
}

///|
#cfg(not(target="js"))
#inline
fn jsonpath_scalar_length(s : String) -> Int32 {
  s.char_length()
}

///|
/// Create a registry pre-populated with all 5 RFC 9535 §2.4.4–2.4.8 standard functions:
/// `length`, `count`, `match`, `search`, and `value`.
pub fn FuncRegistry::default() -> FuncRegistry {
  let reg : FuncRegistry = { funcs: {}, }
  // The two built-ins share private per-registry compiled patterns.
  // Replacing a FuncSpec still replaces the actual invocation as before.
  let regex_cache = RegexCache::new()
  // RFC 9535 §2.4.4: length(ValueType) -> ValueType
  reg.register("length", [FuncType::ValueType], FuncType::ValueType, fn(args) {
    match args[0] {
      FuncValue::Value(Some(Json::String(s))) =>
        FuncValue::Value(
          Some(Json::number(jsonpath_scalar_length(s).to_double())),
        )
      FuncValue::Value(Some(Json::Array(arr))) =>
        FuncValue::Value(Some(Json::number(arr.length().to_double())))
      FuncValue::Value(Some(Json::Object(obj))) =>
        FuncValue::Value(Some(Json::number(obj.length().to_double())))
      _ => FuncValue::Value(None)
    }
  })
  // RFC 9535 §2.4.5: count(NodesType) -> ValueType
  reg.funcs["count"] = {
    param_types: [FuncType::NodesType],
    return_type: FuncType::ValueType,
    invoke: fn(args) {
      match args[0] {
        FuncValue::Nodes(nodes) =>
          FuncValue::Value(Some(Json::number(nodes.length().to_double())))
        _ => FuncValue::Value(None)
      }
    },
    standard_count: true,
  }
  // RFC 9535 §2.4.6: match(ValueType, ValueType) -> LogicalType (full I-Regexp match)
  reg.register(
    "match",
    [FuncType::ValueType, FuncType::ValueType],
    FuncType::LogicalType,
    fn(args) {
      match (args[0], args[1]) {
        (
          FuncValue::Value(Some(Json::String(text))),
          FuncValue::Value(Some(Json::String(pat))),
        ) =>
          FuncValue::Logical(
            match literal_full_match(pat, text) {
              Some(result) => result
              None =>
                match regex_cache.compiled_for(pat) {
                  Some(regex) => regex.full_match(text)
                  None => false
                }
            },
          )
        _ => FuncValue::Logical(false)
      }
    },
  )
  // RFC 9535 §2.4.7: search(ValueType, ValueType) -> LogicalType (substring I-Regexp match)
  reg.register(
    "search",
    [FuncType::ValueType, FuncType::ValueType],
    FuncType::LogicalType,
    fn(args) {
      match (args[0], args[1]) {
        (
          FuncValue::Value(Some(Json::String(text))),
          FuncValue::Value(Some(Json::String(pat))),
        ) =>
          FuncValue::Logical(
            match regex_cache.compiled_for(pat) {
              Some(regex) => regex.search(text)
              None => false
            },
          )
        _ => FuncValue::Logical(false)
      }
    },
  )
  // RFC 9535 §2.4.8: value(NodesType) -> ValueType
  reg.register("value", [FuncType::NodesType], FuncType::ValueType, fn(args) {
    match args[0] {
      FuncValue::Nodes(nodes) =>
        if nodes.length() == 1 {
          FuncValue::Value(Some(nodes[0].value))
        } else {
          FuncValue::Value(None)
        }
      _ => FuncValue::Value(None)
    }
  })
  reg
}

///|
/// Register a custom typed function extension.
pub fn FuncRegistry::register(
  self : FuncRegistry,
  name : String,
  param_types : Array[FuncType],
  return_type : FuncType,
  invoke : (Array[FuncValue]) -> FuncValue,
) -> Unit {
  self.funcs[name] = {
    param_types,
    return_type,
    invoke,
    standard_count: false,
  }
}

///|
/// Look up a function specification by name.
pub fn FuncRegistry::get(self : FuncRegistry, name : String) -> FuncSpec? {
  self.funcs.get(name)
}
