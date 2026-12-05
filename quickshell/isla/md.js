// Markdown de las respuestas de Claude a HTML de Qt (RichText), con color: títulos y negritas del color del agente,
// código en línea con su fondo y enlaces subrayados. `TextEdit.MarkdownText` no deja pintar nada de eso.
// Entiende lo que Claude suele escribir: títulos, párrafos, listas (con sangría), citas, tablas, `código`, **negrita**,
// *cursiva*, ~~tachado~~, [enlaces](url) y ---. Lo que no entiende se queda como texto. Los bloques ``` los separa
// `ChatView.split` antes: aquí solo llega prosa.
.pragma library

function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }

function inline(s, c) {
    const codes = []
    s = s.replace(/`([^`]+)`/g, function (m, code) { codes.push(code); return "\u0001" + (codes.length - 1) + "\u0002" })
    s = esc(s)
    s = s.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, function (m, t, u) {
        return "<a href=\"" + u + "\"><span style=\"color:" + c.link + ";text-decoration:underline\">" + t + "</span></a>" })
    s = s.replace(/\*\*(.+?)\*\*|__(.+?)__/g, function (m, a, b) {
        return "<b><span style=\"color:" + c.bold + "\">" + (a || b) + "</span></b>" })
    s = s.replace(/(^|[^\w*])\*(?![\s*])([^*]+?)\*(?![\w*])/g, function (m, pre, t) { return pre + "<i>" + t + "</i>" })
    s = s.replace(/(^|[^\w])_(?![\s_])([^_]+?)_(?![\w])/g, function (m, pre, t) { return pre + "<i>" + t + "</i>" })
    s = s.replace(/~~(.+?)~~/g, "<s>$1</s>")
    s = s.replace(/\u0001(\d+)\u0002/g, function (m, i) {
        return "<span style=\"font-family:'" + c.mono + "';color:" + c.code + ";background-color:" + c.codeBg + "\">&#8201;" + esc(codes[+i]) + "&#8201;</span>" })
    return s
}

function list(items, c) {
    let html = "", stack = []
    for (const it of items) {
        const tag = it.ordered ? "ol" : "ul"
        while (stack.length && it.indent < stack[stack.length - 1].indent) html += "</li></" + stack.pop().tag + ">"
        if (!stack.length || it.indent > stack[stack.length - 1].indent) {
            html += "<" + tag + " style=\"margin-top:2px;margin-bottom:6px\">"; stack.push({ indent: it.indent, tag: tag })
        } else html += "</li>"
        html += "<li>" + inline(it.text, c)
    }
    while (stack.length) html += "</li></" + stack.pop().tag + ">"
    return html
}

function cells(line) { return line.trim().replace(/^\||\|$/g, "").split("|").map(function (x) { return x.trim() }) }

function table(rows, c) {
    let html = "<table border=\"1\" cellspacing=\"0\" cellpadding=\"5\" style=\"margin-top:4px;margin-bottom:8px;border-color:" + c.line + "\">"
    rows.forEach(function (row, r) {
        html += "<tr>" + cells(row).map(function (cell) {
            return r === 0 ? "<th align=\"left\"><span style=\"color:" + c.head + "\">" + inline(cell, c) + "</span></th>" : "<td>" + inline(cell, c) + "</td>"
        }).join("") + "</tr>"
    })
    return html + "</table>"
}

const SIZES = [0, 19, 17, 15, 14, 14, 14]

function render(text, c) {
    const lines = text.replace(/\r/g, "").split("\n")
    const out = []
    let para = [], i = 0, m
    function flush() {
        if (para.length) { out.push("<p style=\"margin-top:0;margin-bottom:6px\">" + inline(para.join(" "), c) + "</p>"); para = [] }
    }
    while (i < lines.length) {
        const ln = lines[i]
        if (/^\s*$/.test(ln)) { flush(); i++; continue }
        if ((m = /^(#{1,6})\s+(.*?)\s*#*\s*$/.exec(ln))) {
            flush()
            // modo técnico (el «chat técnico» de la v2): títulos chicos, en mayúsculas y con espacio entre letras
            out.push("<p style=\"margin-top:8px;margin-bottom:3px\"><span style=\"font-size:" + (c.tech ? 12 : SIZES[m[1].length]) + "px;font-weight:600;color:" + c.head
                     + (c.tech ? ";letter-spacing:1px" : "") + "\">" + inline(c.tech ? m[2].toUpperCase() : m[2], c) + "</span></p>")
            i++; continue
        }
        if (/^\s*([-*_])(\s*\1){2,}\s*$/.test(ln)) { flush(); out.push("<hr>"); i++; continue }
        if (/^\s*>/.test(ln)) {
            flush()
            const q = []
            while (i < lines.length && /^\s*>/.test(lines[i])) { q.push(lines[i].replace(/^\s*>\s?/, "")); i++ }
            out.push("<blockquote><span style=\"color:" + c.muted + "\">" + inline(q.join(" "), c) + "</span></blockquote>")
            continue
        }
        if (/^\s*\|/.test(ln) && i + 1 < lines.length && /^\s*\|?[\s:|-]+\|?\s*$/.test(lines[i + 1]) && lines[i + 1].indexOf("-") >= 0) {
            flush()
            const rows = [ln]
            i += 2
            while (i < lines.length && /^\s*\|/.test(lines[i])) { rows.push(lines[i]); i++ }
            out.push(table(rows, c))
            continue
        }
        if ((m = /^(\s*)([-*+]|\d+[.)])\s+(.*)$/.exec(ln))) {
            flush()
            const items = []
            while (i < lines.length) {
                const li = /^(\s*)([-*+]|\d+[.)])\s+(.*)$/.exec(lines[i])
                if (li) items.push({ indent: li[1].length, ordered: /\d/.test(li[2]), text: li[3] })
                else if (items.length && /^\s+\S/.test(lines[i])) items[items.length - 1].text += " " + lines[i].trim()   // la sigue en otra línea
                else break
                i++
            }
            out.push(list(items, c))
            continue
        }
        para.push(ln.trim())
        i++
    }
    flush()
    return out.join("")
}
