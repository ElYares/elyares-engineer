.pragma library
// Colorea un bloque de código según su lenguaje y devuelve rich text para un TextEdit (spans con color).
// Sin dependencias: un tokenizador de expresiones regulares por lenguaje. No es un parser; acierta en lo común
// (comentarios, cadenas, números, palabras clave, funciones, tipos) y, en la terminal, el comando, sus banderas y $VARIABLES.

const DARK = { keyword: "#c678dd", string: "#98c379", number: "#d19a66", comment: "#7f8794", func: "#61afef", builtin: "#56b6c2",
               type: "#e5c07b", variable: "#e06c75", flag: "#d19a66", command: "#61afef", constant: "#d19a66", op: "#abb2bf",
               prompt: "#98c379", deco: "#e5c07b", tag: "#e06c75", key: "#e06c75" }
const LIGHT = { keyword: "#a626a4", string: "#50a14f", number: "#986801", comment: "#8a8f98", func: "#4078f2", builtin: "#0184bc",
                type: "#c18401", variable: "#e45649", flag: "#986801", command: "#4078f2", constant: "#986801", op: "#5c6370",
                prompt: "#50a14f", deco: "#c18401", tag: "#e45649", key: "#e45649" }

const SH = ["if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac", "in", "function", "select", "return", "exit", "local", "export", "readonly", "unset", "source"]
const SHELL_PREFIX = ["sudo", "env", "time", "exec", "nohup", "xargs", "watch", "command", "builtin", "doas"]
const KW = {
  python: ["and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise", "return", "try", "while", "with", "yield", "match", "case"],
  js: ["async", "await", "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete", "do", "else", "export", "extends", "finally", "for", "from", "function", "if", "import", "in", "instanceof", "let", "new", "of", "return", "static", "super", "switch", "this", "throw", "try", "typeof", "var", "void", "while", "with", "yield", "interface", "type", "enum", "implements", "public", "private", "protected", "readonly", "as"],
  php: ["abstract", "and", "array", "as", "break", "case", "catch", "class", "clone", "const", "continue", "declare", "default", "do", "echo", "else", "elseif", "extends", "final", "finally", "fn", "for", "foreach", "function", "if", "implements", "include", "instanceof", "interface", "namespace", "new", "or", "private", "protected", "public", "require", "return", "static", "switch", "throw", "trait", "try", "use", "while", "yield", "match", "enum", "readonly"],
  qml: ["import", "property", "signal", "function", "readonly", "required", "component", "id", "on", "as", "if", "else", "for", "while", "return", "const", "let", "var", "new", "true", "false", "null", "undefined"],
  sql: ["select", "from", "where", "and", "or", "not", "in", "is", "null", "join", "left", "right", "inner", "outer", "on", "group", "by", "order", "having", "limit", "offset", "insert", "into", "values", "update", "set", "delete", "create", "table", "alter", "drop", "index", "primary", "key", "foreign", "references", "as", "distinct", "union", "all", "case", "when", "then", "else", "end", "like", "between", "exists", "with"],
  go: ["break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough", "for", "func", "go", "goto", "if", "import", "interface", "map", "package", "range", "return", "select", "struct", "switch", "type", "var"],
  rust: ["as", "async", "await", "break", "const", "continue", "crate", "dyn", "else", "enum", "extern", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return", "self", "Self", "static", "struct", "super", "trait", "type", "unsafe", "use", "where", "while"],
  c: ["auto", "break", "case", "char", "const", "continue", "default", "do", "double", "else", "enum", "extern", "float", "for", "goto", "if", "inline", "int", "long", "register", "return", "short", "signed", "sizeof", "static", "struct", "switch", "typedef", "union", "unsigned", "void", "volatile", "while", "class", "namespace", "template", "public", "private", "protected", "new", "delete", "using", "bool"],
  yaml: [], json: [], css: [], html: [], diff: [], plain: []
}
const CONST = ["True", "False", "None", "true", "false", "null", "undefined", "NULL", "nil", "NaN", "Infinity"]
const BUILTIN = {
  python: ["print", "len", "range", "str", "int", "float", "list", "dict", "set", "tuple", "open", "enumerate", "zip", "map", "filter", "sorted", "sum", "min", "max", "abs", "isinstance", "type", "super", "self", "cls", "input", "bool", "bytes", "repr", "any", "all"],
  js: ["console", "document", "window", "Promise", "Array", "Object", "JSON", "Math", "Map", "Set", "require", "module", "process"],
  php: ["echo", "isset", "empty", "unset", "die", "exit", "print"],
  c: ["printf", "malloc", "free", "std", "cout", "cin", "endl"]
}

const ALIAS = { py: "python", python3: "python", js: "js", javascript: "js", ts: "js", typescript: "js", jsx: "js", tsx: "js", node: "js",
  sh: "bash", bash: "bash", shell: "bash", zsh: "bash", console: "bash", terminal: "bash", cmd: "bash", fish: "bash", shellscript: "bash", "shell-session": "bash",
  php: "php", qml: "qml", sql: "sql", go: "go", golang: "go", rust: "rust", rs: "rust", c: "c", cpp: "c", "c++": "c", h: "c", java: "c", cs: "c", csharp: "c",
  yml: "yaml", yaml: "yaml", json: "json", jsonc: "json", toml: "yaml", ini: "yaml", html: "html", xml: "html", svg: "html", css: "css", scss: "css", diff: "diff", patch: "diff" }

function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
function span(text, color, extra) { return "<span style=\"color:" + color + (extra || "") + "\">" + esc(text) + "</span>" }
function isSpace(ch) { return ch === undefined || ch === " " || ch === "\t" || ch === "\n" }

// La expresión de cada lenguaje: comentario | cadena | variable | número | palabra | símbolo
function commentOf(lang) {
  if (lang === "python" || lang === "bash" || lang === "yaml") return "#[^\\n]*"
  if (lang === "sql") return "--[^\\n]*|/\\*[\\s\\S]*?(?:\\*/|$)"
  if (lang === "html") return "<!--[\\s\\S]*?(?:-->|$)"
  if (lang === "css") return "/\\*[\\s\\S]*?(?:\\*/|$)"
  if (lang === "php") return "//[^\\n]*|#[^\\n]*|/\\*[\\s\\S]*?(?:\\*/|$)"
  if (lang === "json" || lang === "diff" || lang === "plain") return "(?!x)x"
  return "//[^\\n]*|/\\*[\\s\\S]*?(?:\\*/|$)"
}

function highlight(language, code, light) {
  const C = light ? LIGHT : DARK
  const given = (language || "").toLowerCase()
  const lang = ALIAS[given] || (KW[given] !== undefined ? given : null) || (language ? "plain" : (/^\s*\$ /m.test(code) ? "bash" : "plain"))
  if (lang === "plain") return wrap(esc(code))
  if (lang === "diff") return wrap(code.split("\n").map(l => l[0] === "+" ? span(l, C.string) : l[0] === "-" ? span(l, C.variable) : l[0] === "@" ? span(l, C.builtin) : esc(l)).join("\n"))

  const strings = lang === "python" ? "\"\"\"[\\s\\S]*?(?:\"\"\"|$)|'''[\\s\\S]*?(?:'''|$)|\"(?:\\\\.|[^\"\\\\\\n])*\"?|'(?:\\\\.|[^'\\\\\\n])*'?"
                : lang === "js" || lang === "bash" ? "\"(?:\\\\.|[^\"\\\\\\n])*\"?|'(?:\\\\.|[^'\\\\\\n])*'?|`(?:\\\\.|[^`\\\\])*`?"
                : "\"(?:\\\\.|[^\"\\\\\\n])*\"?|'(?:\\\\.|[^'\\\\\\n])*'?"
  const variable = lang === "bash" ? "\\$\\{[^}\\n]*\\}?|\\$[A-Za-z_]\\w*|\\$[0-9?@!#*$]"
                 : lang === "php" ? "\\$[A-Za-z_]\\w*" : lang === "css" ? "--[\\w-]+|\\$[\\w-]+" : "(?!x)x"
  const word = lang === "bash" ? "(?:--?)?[A-Za-z_./~][\\w./~:@%+,-]*"
             : (lang === "yaml" || lang === "css" || lang === "html") ? "@?[A-Za-z_][\\w-]*" : "@?[A-Za-z_]\\w*"
  const re = new RegExp("(" + commentOf(lang) + ")|(" + strings + ")|(" + variable + ")|(0x[0-9a-fA-F]+|\\b\\d[\\d_]*(?:\\.\\d+)?(?:[eE][+-]?\\d+)?\\b)|(" + word + ")|(&&|\\|\\||[|;&<>()=!+\\-*/%^~?:,.{}\\[\\]])", "g")
  const keywords = lang === "bash" ? SH : (KW[lang] || [])
  const builtins = BUILTIN[lang] || []
  const out = []
  let last = 0, m, cmdNext = true, prevKw = "", lineStart = true
  while ((m = re.exec(code)) !== null) {
    if (m.index > last) {
      const gap = code.slice(last, m.index)
      out.push(esc(gap))
      if (gap.indexOf("\n") >= 0) { cmdNext = true; prevKw = "" }
    }
    last = re.lastIndex
    const t = m[0]
    if (m[1] !== undefined) { out.push(span(t, C.comment, ";font-style:italic")); continue }
    if (m[2] !== undefined) { out.push(span(t, C.string)); cmdNext = false; continue }
    if (m[3] !== undefined) { out.push(span(t, C.variable)); cmdNext = false; continue }
    if (m[4] !== undefined) { out.push(span(t, C.number)); continue }
    if (m[6] !== undefined) {
      if (lang === "bash") cmdNext = (t === "|" || t === "||" || t === "&&" || t === ";" || t === "(" || t === "&")
      out.push(span(t, C.op)); continue
    }
    // una palabra
    if (lang === "bash") {
      const before = code[m.index - 1]
      if (t[0] === "-" ) { out.push(span(t, C.flag)); continue }
      if (cmdNext && keywords.indexOf(t) < 0) {
        out.push(span(t, SHELL_PREFIX.indexOf(t) >= 0 ? C.keyword : C.command, ";font-weight:bold"))
        cmdNext = SHELL_PREFIX.indexOf(t) >= 0
        continue
      }
      if (keywords.indexOf(t) >= 0) { out.push(span(t, C.keyword)); cmdNext = (t === "then" || t === "do" || t === "else" || t === "elif" || t === "if" || t === "while" || t === "until"); continue }
      out.push(esc(t)); continue
    }
    if (t[0] === "@") { out.push(span(t, C.deco)); continue }
    // una bandera de bash arriba; aquí: clave de yaml/json/css ("clave:" o "\"clave\":")
    const after = code.slice(re.lastIndex).match(/^[ \t]*(\(|:(?!:))/)
    if (lang === "yaml" && after && after[1] === ":") { out.push(span(t, C.key)); continue }
    if (CONST.indexOf(t) >= 0) { out.push(span(t, C.constant)); continue }
    if (keywords.indexOf(t) >= 0 || (lang === "sql" && keywords.indexOf(t.toLowerCase()) >= 0)) { out.push(span(t, C.keyword)); prevKw = t; continue }
    if (builtins.indexOf(t) >= 0) { out.push(span(t, C.builtin)); continue }
    if (prevKw === "def" || prevKw === "function" || prevKw === "fn" || prevKw === "func") { out.push(span(t, C.func)); prevKw = ""; continue }
    if (prevKw === "class" || prevKw === "struct" || prevKw === "interface" || prevKw === "enum" || prevKw === "trait" || prevKw === "type") { out.push(span(t, C.type)); prevKw = ""; continue }
    if (after && after[1] === "(") { out.push(span(t, C.func)); continue }
    if (/^[A-Z][A-Za-z0-9_]*$/.test(t) && t.length > 1 && lang !== "css") { out.push(span(t, C.type)); continue }
    if (lang === "html" || lang === "css") { out.push(esc(t)); continue }
    out.push(esc(t))
  }
  if (last < code.length) out.push(esc(code.slice(last)))
  return wrap(out.join(""))
}

function wrap(body) { return "<div style=\"white-space:pre\">" + body + "</div>" }
