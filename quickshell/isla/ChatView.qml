// El chat de la sesión a la vista, al estilo de OpenCode (el mismo que el de la isla de GTK con `chat_tech`):
// lo tuyo en un bloque a todo lo ancho con una barra del color del agente, lo de Claude como texto suelto con su
// markdown, los bloques de código en su caja con «copiar», y al acabar cada turno su pie `▣ agente · modelo · tiempo`.
// Todo el texto se puede seleccionar con el ratón. Debajo, la caja (Enter manda, Shift+Enter salta de línea) y la
// línea de estado: con quién hablas, el modelo, el esfuerzo, el modo plan y lo lleno que va el contexto.
import QtQuick
import "highlight.js" as HL
import "md.js" as MD

Item {
    id: root
    property bool tech: false                 // «Modo técnico»: esquinas rectas, bordes de 1 px y letra monoespaciada
    readonly property string fam: tech ? "JetBrainsMono Nerd Font" : ""
    function sq(r) { return tech ? 0 : r }
    property var chat: ({})                 // snap.panels.chat (ver `Island.ui_chat`)
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    property color agent: "#cbb693"         // el color del personaje con el que se habla
    property color bg: "#161a20"
    property color ok: "#35d07f"            // los colores de aviso: los pasa la isla (más oscuros sobre un fondo claro)
    property color err: "#ff4d5e"
    property color warn: "#ffd23f"
    property color hot: "#ff9f43"
    readonly property bool lightBg: bg.hslLightness > 0.55
    readonly property color agentInk: lightBg ? Qt.darker(agent, 1.9) : agent      // el color del personaje como texto
    property string sprites: ""             // la carpeta con los monos de la v2 (PNG que genera el daemon); '' = aún no están
    signal send(string text)
    signal stop()
    signal attach(string path)                  // un archivo soltado en el chat
    signal paste()                              // Ctrl+V: el daemon mira si el portapapeles trae una imagen o archivos
    signal word(string w)                       // la palabra con «/», «@» o «#» en la que está el cursor ('' si no hay)
    signal choose(string what, string value)   // 'agent' | 'model' | 'effort' | 'plan' | 'new' | 'split' | 'switch' | 'drop'

    readonly property bool typing: edit.activeFocus      // la isla no se cierra mientras escribes
    readonly property var entries: chat && chat.entries ? chat.entries : []
    ListModel { id: rows }
    // Cada estado trae la conversación entera: se pone en el modelo por índice (no se rehace la lista, que
    // reiniciaba el scroll y la selección con cada evento): solo cambia lo que cambió.
    function syncRows() {
        const e = entries
        for (let i = 0; i < e.length; i++) {
            if (i >= rows.count) rows.append({ kind: e[i].kind, text: e[i].text })
            else {
                const r = rows.get(i)
                if (r.kind !== e[i].kind) rows.setProperty(i, "kind", e[i].kind)
                if (r.text !== e[i].text) rows.setProperty(i, "text", e[i].text)
            }
        }
        if (rows.count > e.length) rows.remove(e.length, rows.count - e.length)
    }
    onEntriesChanged: syncRows()
    Component.onCompleted: syncRows()
    readonly property var convs: chat && chat.convs ? chat.convs : []
    readonly property int maxInput: 140                   // lo que crece la caja (unas 6 líneas) antes de hacer scroll
    readonly property string mono: "JetBrainsMono Nerd Font"
    property string menu: ""                              // el menú abierto de la línea de estado: agent | model | effort

    readonly property var attached: chat && chat.attach ? chat.attach : []
    readonly property int attaching: chat && chat.attach_busy ? chat.attach_busy : 0       // adjuntos que se están leyendo
    readonly property string attachError: chat && chat.attach_error ? chat.attach_error : ""

    // Soltar imágenes o documentos en cualquier parte del chat los adjunta.
    DropArea {
        id: dropZone
        anchors.fill: parent; z: 10
        keys: ["text/uri-list"]
        onDropped: drop => { root.attach(drop.urls.map(u => u.toString()).join("\n")); edit.forceActiveFocus() }
        Rectangle { anchors.fill: parent; visible: dropZone.containsDrag; radius: root.sq(8); color: Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.16)
                    border.width: 2; border.color: root.agent
                    Text { font.family: root.fam; anchors.centerIn: parent; color: root.fg; font.pixelSize: 15; text: "Suelta aquí imágenes o documentos" } }
    }

    // Lo adjuntado, encima de la línea de estado: clic en la ✕ lo quita.
    Row {
        id: tray
        visible: root.attached.length > 0 || root.attaching > 0 || root.attachError !== ""
        anchors { left: parent.left; bottom: status.top; bottomMargin: 6 }
        spacing: 5
        Rectangle {                                                    // mientras se leen: se nota que sí está pasando algo
            visible: root.attaching > 0
            height: 22; radius: root.sq(11); width: busyLabel.width + 20
            color: Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.22)
            Text { font.family: root.fam; id: busyLabel; x: 10; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.fg
                   SequentialAnimation on opacity { running: root.attaching > 0; loops: Animation.Infinite
                       NumberAnimation { to: 0.4; duration: 600 } NumberAnimation { to: 1; duration: 600 } }
                   text: "⏳ Adjuntando" + (root.attaching > 1 ? " " + root.attaching + " archivos…" : "…") }
        }
        Rectangle {                                                    // por qué no se pudo
            visible: root.attachError !== ""
            height: 22; radius: root.sq(11); width: errLabel.width + 20
            color: Qt.rgba(1, 0.30, 0.37, 0.22)
            Text { font.family: root.fam; id: errLabel; x: 10; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.err; text: "✖ " + root.attachError }
        }
        Repeater {
            model: root.attached
            delegate: Rectangle {
                height: 22; radius: root.sq(11); width: trayLabel.width + 34
                color: Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.22)
                Text { font.family: root.fam; id: trayLabel; x: 9; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.fg
                       text: (modelData.image ? "🖼 " : "📄 ") + (modelData.name.length > 22 ? modelData.name.slice(0, 21) + "…" : modelData.name) }
                Text { font.family: root.fam; x: parent.width - 18; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.fg; text: "✕"
                       MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: root.choose("unattach", String(index)) } }
            }
        }
    }

    // La lista de «/» (comandos), «@» (agentes y archivos) y «#» (proyectos): la arma el daemon con la palabra que se manda.
    readonly property var suggest: chat && chat.suggest && edit.activeFocus && !quiet ? chat.suggest : []
    property bool quiet: false                            // Esc cierra la lista hasta que se siga escribiendo
    property int pick: 0
    property string lastWord: ""
    function token() {                                    // [signo, palabra, inicio, fin] bajo el cursor, o null
        const t = edit.text, cur = edit.cursorPosition
        let a = cur
        while (a > 0 && !/\s/.test(t[a - 1])) a--
        if (a === cur || "/@#".indexOf(t[a]) < 0) return null
        let b = cur
        while (b < t.length && !/\s/.test(t[b])) b++
        return [t[a], t.slice(a, cur), a, b]
    }
    function prefill(text) { edit.text = text; edit.cursorPosition = text.length; edit.forceActiveFocus() }   // lo que pide el panel Git (rama nueva, editar el commit)
    function wordNow() { const k = token(); return k ? k[1] : "" }
    function syncWord() {
        const w = wordNow()
        if (w === lastWord) return
        lastWord = w; pick = 0; quiet = false
        root.word(w)
    }
    function complete(name) {                             // pone lo elegido en el sitio de la palabra, o pasa al proyecto
        const k = token()
        if (!k) return
        if (k[0] === "#") {
            edit.text = edit.text.slice(0, k[2]) + edit.text.slice(k[3]).replace(/^ +/, "")
            edit.cursorPosition = k[2]
            root.choose("project", name)
            return
        }
        const head = edit.text.slice(0, k[2]) + k[0] + name + " "
        edit.text = head + edit.text.slice(k[3]).replace(/^ +/, "")
        edit.cursorPosition = head.length
    }

    // Parte un texto de Claude en trozos de prosa y de código (``` … ```); un bloque sin cerrar (streaming) cuenta como código.
    function split(text) {
        const out = []
        const re = /```([^\n`]*)\n([\s\S]*?)(```|$)/g
        let last = 0, m
        while ((m = re.exec(text)) !== null) {
            if (m.index > last) out.push({ code: false, lang: "", text: text.slice(last, m.index) })
            out.push({ code: true, lang: m[1].trim(), text: m[2].replace(/\n$/, "") })
            last = re.lastIndex
            if (m[3] === "") break
        }
        if (last < text.length) out.push({ code: false, lang: "", text: text.slice(last) })
        return out.filter(p => p.code || p.text.trim() !== "")
    }

    function sprite(role, busy, size) {
        return root.sprites ? "file://" + root.sprites + "/" + role + "-" + (busy ? "working" : "idle") + "-" + size + ".png" : ""
    }

    // Una tarjeta por agente de la familia: su mono, qué hace y cuántas conversaciones tiene aquí. Clic: habla con él.
    component AgentGrid: Grid {
        columns: 3; spacing: 8
        Repeater {
            model: root.chat && root.chat.agents ? root.chat.agents : []
            delegate: Rectangle {
                readonly property color tone: modelData.accent ? modelData.accent : root.accent
                width: Math.floor((root.width - 16) / 3); height: 66; radius: root.sq(12)
                color: modelData.current ? Qt.rgba(tone.r, tone.g, tone.b, 0.22) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.06)
                border.width: 1; border.color: modelData.current ? Qt.rgba(tone.r, tone.g, tone.b, 0.8) : "transparent"
                Badge { x: 10; y: 16; size: 34; role: modelData.role; tone: parent.tone; ring: modelData.busy ? root.ok : "transparent" }
                Text { font.family: root.fam; x: 54; y: 12; width: parent.width - 62; elide: Text.ElideRight; color: root.fg; font.pixelSize: 13; font.bold: true
                       text: modelData.name.replace("elyares-", "") }
                Text { font.family: root.fam; x: 54; y: 31; width: parent.width - 62; elide: Text.ElideRight; font.pixelSize: 11
                       color: modelData.busy ? root.ok : root.fg; opacity: modelData.busy ? 1 : 0.6
                       text: modelData.busy ? "trabaja" + (modelData.detail ? " · " + modelData.detail : "")
                           : modelData.convs > 0 ? modelData.convs + (modelData.convs > 1 ? " conversaciones" : " conversación") : "libre" }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.choose("agent", modelData.agent); root.menu = "" } }
            }
        }
    }

    Column {                                // el chat vacío: a quién le hablas
        visible: !root.entries.length
        anchors { left: parent.left; right: parent.right; top: convRow.visible ? convRow.bottom : parent.top; topMargin: convRow.visible ? 6 : 0 }
        spacing: 10
        Text { font.family: root.fam; color: root.fg; opacity: 0.6; font.pixelSize: 14; text: "Escribe abajo para hablar con Claude, o elige con quién:" }
        AgentGrid {}
    }

    // Las conversaciones de este agente en este proyecto, cuando hay más de una («Otro chat»): clic cambia, × cierra.
    Row {
        id: convRow
        visible: root.convs.length > 1
        spacing: 5; height: visible ? 24 : 0
        Repeater {
            model: root.convs
            delegate: Rectangle {
                height: 22; radius: root.sq(11); width: convLabel.width + (modelData.index > 0 && !modelData.busy ? 40 : 22)
                color: modelData.index === root.chat.conv ? Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.30) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
                Rectangle { x: 7; y: 8; width: 6; height: 6; radius: 3; color: modelData.busy ? root.ok : root.fg; opacity: modelData.busy ? 1 : 0.4 }
                Text { font.family: root.fam; id: convLabel; x: 18; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.fg
                       text: (modelData.index + 1) + " · " + modelData.title }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.choose("switch", String(modelData.index)) }
                Text { font.family: root.fam;                                                   // la × (la de siempre y las que trabajan no se cierran)
                    visible: modelData.index > 0 && !modelData.busy
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    text: "×"; font.pixelSize: 13; color: root.fg; opacity: 0.7
                    MouseArea { anchors { fill: parent; margins: -4 } cursorShape: Qt.PointingHandCursor; onClicked: root.choose("drop", String(modelData.index)) }
                }
            }
        }
    }

    ListView {
        id: list
        anchors { left: parent.left; right: parent.right; top: convRow.visible ? convRow.bottom : parent.top; topMargin: convRow.visible ? 6 : 0; bottom: status.top; bottomMargin: tray.visible ? 34 : 6 }
        clip: true; spacing: 10
        model: rows
        footer: Item {                                      // mientras Claude trabaja sin escribir (herramientas), se nota
            width: list.width; height: root.chat.busy ? 22 : 0; visible: !!root.chat.busy
            Text { font.family: root.fam; x: 4; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: root.agentInk
                   SequentialAnimation on opacity { running: root.chat.busy === true; loops: Animation.Infinite
                       NumberAnimation { to: 0.35; duration: 700 } NumberAnimation { to: 1; duration: 700 } }
                   text: "● trabajando…" }
        }
        property bool stick: true                           // al final, sigue lo nuevo; si subes a leer, se queda donde estás
        onMovementEnded: stick = atYEnd
        onCountChanged: if (stick) positionViewAtEnd()
        onContentHeightChanged: if (stick) positionViewAtEnd()
        delegate: Item {
            id: row
            readonly property string kind: model.kind
            readonly property string body: model.text
            readonly property bool mine: kind === "you" || kind === "flow"
            readonly property bool small: kind === "foot" || kind === "note"
            width: list.width
            height: mine ? mineText.height + 16 : small ? smallText.height : answerCol.height

            // lo tuyo: un bloque teñido con la barra del color del agente
            Rectangle {
                visible: row.mine
                anchors.fill: parent; radius: 3
                color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.06)
                Rectangle { width: 3; height: parent.height; radius: 1.5; color: root.agent }
            }
            TextEdit { font.family: root.fam;
                id: mineText
                visible: row.mine
                x: 14; y: 8; width: parent.width - 24
                readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
                color: root.fg; font.pixelSize: 14; selectionColor: root.agent; selectedTextColor: root.bg
                text: row.body
            }

            // lo de Claude: prosa con su markdown y bloques de código en su caja
            Column {
                id: answerCol
                visible: row.kind === "claude" || row.kind === "error" || row.kind === "plan"
                x: 4; width: parent.width - 8; spacing: 6
                Repeater {
                    model: row.kind === "error" ? [{ code: false, lang: "", text: row.body }] : root.split(row.body)
                    delegate: Loader {
                        width: answerCol.width
                        sourceComponent: modelData.code ? codeBox : prose
                        property var piece: modelData
                        property bool isError: row.kind === "error"
                    }
                }
            }

            // el pie de un turno y los avisos
            TextEdit { font.family: root.fam;
                id: smallText
                visible: row.small
                x: 4; width: parent.width - 8
                readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; textFormat: TextEdit.RichText
                color: root.fg; opacity: 0.6; font.pixelSize: 12
                text: row.kind === "foot" ? "<font color='" + root.agentInk + "'>▣</font>&nbsp;&nbsp;" + row.body.replace(/&/g, "&amp;").replace(/</g, "&lt;") : row.body
            }
        }
    }

    // Arrastrar con el botón derecho sube y baja la conversación (el izquierdo selecciona texto; la rueda también).
    DragHandler {
        id: scrollDrag
        target: null
        acceptedButtons: Qt.RightButton
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        property real startY: 0
        onActiveChanged: {
            if (active) startY = list.contentY
            else list.stick = list.atYEnd                        // si la dejas al final, vuelve a seguir lo nuevo
        }
        onCentroidChanged: {
            if (!active) return
            const dy = centroid.scenePosition.y - centroid.scenePressPosition.y
            const max = Math.max(list.originY, list.originY + list.contentHeight - list.height)
            list.contentY = Math.max(list.originY, Math.min(max, startY - dy))
            list.stick = false
        }
    }

    // los colores del markdown: títulos y negritas del color del agente; el código, con su fondo
    readonly property var mdColors: ({
        head: String(root.agentInk), bold: String(root.agentInk), link: String(root.agentInk),
        code: String(root.fg), codeBg: String(Qt.tint(root.bg, Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12))),
        tech: root.tech, muted: String(Qt.tint(root.bg, Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.65))), line: String(Qt.tint(root.bg, Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.25))), mono: root.mono })

    // prosa: markdown con color, seleccionable
    Component {
        id: prose
        TextEdit { font.family: root.fam;
            readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
            textFormat: isError ? TextEdit.PlainText : TextEdit.RichText
            color: isError ? root.err : root.fg; font.pixelSize: 14
            selectionColor: root.agent; selectedTextColor: root.bg
            text: isError ? piece.text : MD.render(piece.text, root.mdColors)
            onLinkActivated: link => Qt.openUrlExternally(link)
        }
    }

    // un bloque de código: caja con el filo del agente, el lenguaje, «copiar» y el texto seleccionable en monoespaciada
    Component {
        id: codeBox
        Rectangle {
            implicitHeight: codeText.height + 30
            radius: root.sq(5)
            color: root.tech ? "transparent" : Qt.rgba(0, 0, 0, root.bg.hslLightness > 0.5 ? 0.05 : 0.30)
            border.width: 1; border.color: Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.45)
            property bool copied: false
            Text { font.family: root.fam;
                x: 10; y: 4; color: root.fg; opacity: 0.55; font.pixelSize: 11
                text: piece.lang
            }
            Text { font.family: root.fam;
                anchors { right: parent.right; rightMargin: 10 }
                y: 4; font.pixelSize: 11
                color: parent.copied ? root.ok : root.fg; opacity: parent.copied ? 1 : 0.6
                text: parent.copied ? "copiado ✓" : "copiar"
                MouseArea {
                    anchors { fill: parent; margins: -4 }
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { plain.selectAll(); plain.copy(); plain.deselect(); parent.parent.copied = true; resetCopy.restart() }
                }
            }
            Timer { id: resetCopy; interval: 1500; onTriggered: parent.copied = false }
            TextEdit {
                id: codeText
                x: 10; y: 22; width: parent.width - 20
                readOnly: true; selectByMouse: true; wrapMode: TextEdit.NoWrap; textFormat: TextEdit.RichText
                color: root.fg; font.family: root.mono; font.pixelSize: 13
                selectionColor: root.agent; selectedTextColor: root.bg
                text: HL.highlight(piece.lang, piece.text, root.bg.hslLightness > 0.5)
            }
            TextEdit { font.family: root.fam; id: plain; visible: false; text: piece.text }          // lo que se copia: el código tal cual, sin colores
        }
    }

    // ── la línea de estado: con quién hablas, modelo, esfuerzo, plan y contexto ─────────────────────────
    Row {
        id: status
        anchors { left: parent.left; bottom: field.top; bottomMargin: 6 }
        spacing: 6
        component Chip: Rectangle {
            property string label: ""
            property color tone: root.fg
            property bool lit: false
            property string role: ""             // su insignia a la izquierda
            property bool busy: false
            signal tapped()
            height: role ? 26 : 20; width: chipText.width + 16 + (role ? 24 : 0); radius: root.sq(height / 2)
            border.width: root.tech ? 1 : 0; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.22)
            color: lit ? Qt.rgba(tone.r, tone.g, tone.b, 0.28) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
            Badge { visible: parent.role !== ""; x: 4; y: 3; size: 20; role: parent.role; tone: root.agent; ring: parent.busy ? root.ok : "transparent" }
            Text { font.family: root.fam; id: chipText; x: parent.role ? 28 : 8; anchors.verticalCenter: parent.verticalCenter; text: parent.label; font.pixelSize: 11
                   color: parent.lit ? (root.lightBg ? Qt.darker(parent.tone, 1.9) : parent.tone) : root.fg }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.tapped() }
        }
        Chip { label: (root.chat.agent ? root.chat.agent.replace("elyares-", "") : "engineer") + " ▾"; tone: root.agent; lit: true
               role: root.chat.agent ? root.chat.agent.replace("elyares-", "") : "engineer"; busy: !!root.chat.busy
               onTapped: root.menu = root.menu === "agent" ? "" : "agent" }
        Chip { label: (root.chat.model || "modelo") + " ▾"; onTapped: root.menu = root.menu === "model" ? "" : "model" }
        Chip { label: (root.chat.effort || "esfuerzo") + " ▾"; onTapped: root.menu = root.menu === "effort" ? "" : "effort" }
        Chip { label: root.chat.plan ? "plan" : "sin plan"; tone: root.warn; lit: !!root.chat.plan; onTapped: root.choose("plan", "") }
        Chip { label: "＋ Nueva"; onTapped: root.choose("new", "") }
        Chip { label: "⧉ Otro"; visible: !!root.chat.can_split; onTapped: root.choose("split", "") }
        Text { font.family: root.fam; anchors.verticalCenter: parent.verticalCenter; visible: !!root.chat.context; font.pixelSize: 11; color: root.fg; opacity: 0.6
               text: root.chat.context + " %" }
    }

    // el menú de agentes: la cuadrícula de tarjetas, encima de la línea de estado
    Rectangle {
        visible: root.menu === "agent"
        anchors { left: parent.left; right: parent.right; bottom: status.top; bottomMargin: 4 }
        height: agentPop.height + 16; radius: root.sq(12); z: 6
        color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0.98)
        border.width: 1; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
        AgentGrid { id: agentPop; x: 8; y: 8 }
    }

    // el menú abierto (modelo o esfuerzo), encima de la línea de estado
    Rectangle {
        visible: root.menu === "model" || root.menu === "effort"
        anchors { left: parent.left; bottom: status.top; bottomMargin: 4 }
        width: 190; height: menuCol.height + 12; radius: root.sq(8)
        color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0.97)
        border.width: 1; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
        Column {
            id: menuCol
            x: 6; y: 6; width: parent.width - 12
            Repeater {
                model: root.menu === "agent" ? root.chat.agents : root.menu === "model" ? root.chat.models : root.menu === "effort" ? root.chat.efforts : []
                delegate: Rectangle {
                    width: menuCol.width; height: 26; radius: root.sq(5)
                    color: hover.containsMouse ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12) : "transparent"
                    Rectangle { visible: root.menu === "agent"; x: 6; y: 9; width: 8; height: 8; radius: 4; color: modelData.accent ? modelData.accent : root.accent }
                    Text { font.family: root.fam; x: root.menu === "agent" ? 22 : 10; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: root.fg
                           text: (modelData.current ? "✓ " : "") + (root.menu === "agent" ? modelData.name.replace("elyares-", "") : modelData.name) }
                    MouseArea { id: hover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { root.choose(root.menu, root.menu === "agent" ? modelData.agent : modelData.key); root.menu = "" } }
                }
            }
        }
    }

    // la lista de lo que casa con la palabra, justo encima de la línea de estado
    Rectangle {
        visible: root.suggest.length > 0
        anchors { left: parent.left; right: parent.right; bottom: status.top; bottomMargin: root.attached.length ? 32 : 4 }
        height: Math.min(root.suggest.length, 7) * 24 + 8; radius: root.sq(8); z: 5
        color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0.98)
        border.width: 1; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
        ListView {
            id: sugList
            anchors { fill: parent; margins: 4 }
            clip: true; model: root.suggest; currentIndex: Math.min(root.pick, root.suggest.length - 1)
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: Rectangle {
                width: sugList.width; height: 24; radius: root.sq(5)
                color: index === sugList.currentIndex ? Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.22) : "transparent"
                Text { font.family: root.fam; id: sugName; x: 8; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: root.agent
                       text: (chat.sigil || "/") + modelData.name; elide: Text.ElideMiddle; width: Math.min(implicitWidth, parent.width * 0.6) }
                Text { font.family: root.fam; x: sugName.width + 18; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.fg; opacity: 0.6
                       width: parent.width - x - 8; elide: Text.ElideRight; text: modelData.desc }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.complete(modelData.name); edit.forceActiveFocus() } }
            }
        }
    }

    Rectangle {
        id: field
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Math.min(root.maxInput, Math.max(34, edit.contentHeight + 18)); radius: root.sq(6)
        color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.06)
        border.width: 1; border.color: edit.activeFocus ? root.agent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
        Rectangle { width: 3; height: parent.height; radius: 1.5; color: root.agent; opacity: edit.activeFocus ? 1 : 0.4 }

        Flickable {
            id: scroller
            anchors { left: parent.left; right: stopBtn.visible ? stopBtn.left : parent.right; top: parent.top; bottom: parent.bottom
                      leftMargin: 14; rightMargin: 8; topMargin: 9; bottomMargin: 9 }
            clip: true; contentWidth: width; contentHeight: edit.contentHeight
            boundsBehavior: Flickable.StopAtBounds
            function follow() {                                  // el cursor siempre a la vista
                const r = edit.cursorRectangle
                if (r.y < contentY) contentY = r.y
                else if (r.y + r.height > contentY + height) contentY = r.y + r.height - height
            }
            TextEdit { font.family: root.fam;
                id: edit
                width: scroller.width
                color: root.fg; font.pixelSize: 14; wrapMode: TextEdit.Wrap
                selectByMouse: true; selectionColor: root.agent; selectedTextColor: root.bg
                onCursorRectangleChanged: scroller.follow()
                onTextChanged: root.syncWord()
                onCursorPositionChanged: root.syncWord()
                Keys.onPressed: event => {
                    if (event.matches(StandardKey.Paste)) root.paste()          // no se acepta: el texto se pega como siempre
                    const n = root.suggest.length
                    if (n > 0 && (event.key === Qt.Key_Down || event.key === Qt.Key_Up)) {
                        event.accepted = true
                        root.pick = (Math.min(root.pick, n - 1) + (event.key === Qt.Key_Down ? 1 : n - 1)) % n
                    } else if (n > 0 && root.token() && event.key === Qt.Key_Tab) {
                        event.accepted = true
                        root.complete(root.suggest[Math.min(root.pick, n - 1)].name)
                    } else if (n > 0 && root.token() && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)
                               && edit.text.slice(root.token()[2], root.token()[3]) !== root.token()[0] + root.suggest[Math.min(root.pick, n - 1)].name) {
                        event.accepted = true                                  // Enter sobre la lista elige; otro Enter manda
                        root.complete(root.suggest[Math.min(root.pick, n - 1)].name)
                    } else if (n > 0 && event.key === Qt.Key_Escape) {
                        event.accepted = true
                        root.quiet = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (event.modifiers & Qt.ShiftModifier) return        // Shift+Enter: salto de línea (lo normal)
                        event.accepted = true
                        if (edit.text.trim() || root.attached.length) { root.send(edit.text.trim()); edit.text = "" }
                    } else if (event.key === Qt.Key_Escape) {
                        event.accepted = true
                        edit.focus = false                                       // suelta el teclado
                    }
                }
                Text { font.family: root.fam; visible: !edit.text; color: root.fg; opacity: 0.45; font.pixelSize: 14
                       text: root.chat.busy ? "Claude está trabajando… (Enter lo deja en cola)" : "Escribe · Enter manda · Shift+Enter, otra línea" }
            }
        }
        Rectangle {                                          // cortar el turno en curso
            id: stopBtn
            visible: !!root.chat.busy
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            width: 52; height: 20; radius: root.sq(10); color: root.err
            Text { font.family: root.fam; anchors.centerIn: parent; text: "Parar"; color: "white"; font.pixelSize: 11; font.bold: true }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.stop() }
        }
    }

    onVisibleChanged: if (visible) edit.forceActiveFocus()
    function focusInput() { edit.forceActiveFocus() }
}
