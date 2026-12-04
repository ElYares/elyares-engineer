// El chat de la sesión a la vista, al estilo de OpenCode (el mismo que el de la isla de GTK con `chat_tech`):
// lo tuyo en un bloque a todo lo ancho con una barra del color del agente, lo de Claude como texto suelto con su
// markdown, los bloques de código en su caja con «copiar», y al acabar cada turno su pie `▣ agente · modelo · tiempo`.
// Todo el texto se puede seleccionar con el ratón. Debajo, la caja (Enter manda, Shift+Enter salta de línea) y la
// línea de estado: con quién hablas, el modelo, el esfuerzo, el modo plan y lo lleno que va el contexto.
import QtQuick
import "highlight.js" as HL

Item {
    id: root
    property var chat: ({})                 // snap.panels.chat (ver `Island.ui_chat`)
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    property color agent: "#cbb693"         // el color del personaje con el que se habla
    property color bg: "#161a20"
    property string sprites: ""             // la carpeta con los monos de la v2 (PNG que genera el daemon); '' = aún no están
    signal send(string text)
    signal stop()
    signal attach(string path)                  // un archivo soltado en el chat
    signal paste()                              // Ctrl+V: el daemon mira si el portapapeles trae una imagen o archivos
    signal word(string w)                       // la palabra con «/», «@» o «#» en la que está el cursor ('' si no hay)
    signal choose(string what, string value)   // 'agent' | 'model' | 'effort' | 'plan' | 'new' | 'split' | 'switch' | 'drop'

    readonly property bool typing: edit.activeFocus      // la isla no se cierra mientras escribes
    readonly property var entries: chat && chat.entries ? chat.entries : []
    readonly property var convs: chat && chat.convs ? chat.convs : []
    readonly property int maxInput: 140                   // lo que crece la caja (unas 6 líneas) antes de hacer scroll
    readonly property string mono: "JetBrainsMono Nerd Font"
    property string menu: ""                              // el menú abierto de la línea de estado: agent | model | effort

    readonly property var attached: chat && chat.attach ? chat.attach : []

    // Soltar imágenes o documentos en cualquier parte del chat los adjunta.
    DropArea {
        id: dropZone
        anchors.fill: parent; z: 10
        keys: ["text/uri-list"]
        onDropped: drop => { for (const u of drop.urls) root.attach(u.toString()); edit.forceActiveFocus() }
        Rectangle { anchors.fill: parent; visible: dropZone.containsDrag; radius: 8; color: Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.16)
                    border.width: 2; border.color: root.agent
                    Text { anchors.centerIn: parent; color: root.fg; font.pixelSize: 15; text: "Suelta aquí imágenes o documentos" } }
    }

    // Lo adjuntado, encima de la línea de estado: clic en la ✕ lo quita.
    Row {
        id: tray
        visible: root.attached.length > 0
        anchors { left: parent.left; bottom: status.top; bottomMargin: 6 }
        spacing: 5
        Repeater {
            model: root.attached
            delegate: Rectangle {
                height: 22; radius: 11; width: trayLabel.width + 34
                color: Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.22)
                Text { id: trayLabel; x: 9; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.fg
                       text: (modelData.image ? "🖼 " : "📄 ") + (modelData.name.length > 22 ? modelData.name.slice(0, 21) + "…" : modelData.name) }
                Text { x: parent.width - 18; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.fg; text: "✕"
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
                width: Math.floor((root.width - 16) / 3); height: 66; radius: 12
                color: modelData.current ? Qt.rgba(tone.r, tone.g, tone.b, 0.22) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.06)
                border.width: 1; border.color: modelData.current ? Qt.rgba(tone.r, tone.g, tone.b, 0.8) : "transparent"
                Rectangle { visible: !root.sprites; x: 14; y: 22; width: 20; height: 20; radius: 10; color: tone }
                Image {
                    x: 8; y: 9; width: 38; height: 48
                    source: root.sprite(modelData.role, modelData.busy, 48)
                    fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true; asynchronous: true
                }
                Text { x: 54; y: 12; width: parent.width - 62; elide: Text.ElideRight; color: root.fg; font.pixelSize: 13; font.bold: true
                       text: modelData.name.replace("elyares-", "") }
                Text { x: 54; y: 31; width: parent.width - 62; elide: Text.ElideRight; font.pixelSize: 11
                       color: modelData.busy ? "#35d07f" : root.fg; opacity: modelData.busy ? 1 : 0.6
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
        Text { color: root.fg; opacity: 0.6; font.pixelSize: 14; text: "Escribe abajo para hablar con Claude, o elige con quién:" }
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
                height: 22; radius: 11; width: convLabel.width + (modelData.index > 0 && !modelData.busy ? 40 : 22)
                color: modelData.index === root.chat.conv ? Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.30) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
                Rectangle { x: 7; y: 8; width: 6; height: 6; radius: 3; color: modelData.busy ? "#35d07f" : root.fg; opacity: modelData.busy ? 1 : 0.4 }
                Text { id: convLabel; x: 18; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.fg
                       text: (modelData.index + 1) + " · " + modelData.title }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.choose("switch", String(modelData.index)) }
                Text {                                                   // la × (la de siempre y las que trabajan no se cierran)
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
        model: root.entries
        property bool stick: true                           // al final, sigue lo nuevo; si subes a leer, se queda donde estás
        onMovementEnded: stick = atYEnd
        onCountChanged: if (stick) positionViewAtEnd()
        onContentHeightChanged: if (stick) positionViewAtEnd()
        delegate: Item {
            id: row
            readonly property string kind: modelData.kind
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
            TextEdit {
                id: mineText
                visible: row.mine
                x: 14; y: 8; width: parent.width - 24
                readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
                color: root.fg; font.pixelSize: 14; selectionColor: root.agent; selectedTextColor: root.bg
                text: modelData.text
            }

            // lo de Claude: prosa con su markdown y bloques de código en su caja
            Column {
                id: answerCol
                visible: row.kind === "claude" || row.kind === "error"
                x: 4; width: parent.width - 8; spacing: 6
                Repeater {
                    model: row.kind === "error" ? [{ code: false, lang: "", text: modelData.text }] : root.split(modelData.text)
                    delegate: Loader {
                        width: answerCol.width
                        sourceComponent: modelData.code ? codeBox : prose
                        property var piece: modelData
                        property bool isError: row.kind === "error"
                    }
                }
            }

            // el pie de un turno y los avisos
            TextEdit {
                id: smallText
                visible: row.small
                x: 4; width: parent.width - 8
                readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; textFormat: TextEdit.RichText
                color: root.fg; opacity: 0.6; font.pixelSize: 12
                text: row.kind === "foot" ? "<font color='" + root.agent + "'>▣</font>&nbsp;&nbsp;" + modelData.text.replace(/&/g, "&amp;").replace(/</g, "&lt;") : modelData.text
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

    // prosa: markdown seleccionable
    Component {
        id: prose
        TextEdit {
            readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
            textFormat: isError ? TextEdit.PlainText : TextEdit.MarkdownText
            color: isError ? "#ff4d5e" : root.fg; font.pixelSize: 14
            selectionColor: root.agent; selectedTextColor: root.bg
            text: piece.text
            onLinkActivated: link => Qt.openUrlExternally(link)
        }
    }

    // un bloque de código: caja con el filo del agente, el lenguaje, «copiar» y el texto seleccionable en monoespaciada
    Component {
        id: codeBox
        Rectangle {
            implicitHeight: codeText.height + 30
            radius: 5
            color: Qt.rgba(0, 0, 0, root.bg.hslLightness > 0.5 ? 0.05 : 0.30)
            border.width: 1; border.color: Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.45)
            property bool copied: false
            Text {
                x: 10; y: 4; color: root.fg; opacity: 0.55; font.pixelSize: 11
                text: piece.lang
            }
            Text {
                anchors { right: parent.right; rightMargin: 10 }
                y: 4; font.pixelSize: 11
                color: parent.copied ? "#35d07f" : root.fg; opacity: parent.copied ? 1 : 0.6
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
            TextEdit { id: plain; visible: false; text: piece.text }          // lo que se copia: el código tal cual, sin colores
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
            property string icon: ""             // un mono de 20 px a la izquierda
            signal tapped()
            height: icon ? 26 : 20; width: chipText.width + 16 + (icon ? 18 : 0); radius: height / 2
            color: lit ? Qt.rgba(tone.r, tone.g, tone.b, 0.28) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
            Image { visible: parent.icon !== ""; x: 5; y: 2; width: 16; height: 22; source: parent.icon
                    fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true; asynchronous: true }
            Text { id: chipText; x: parent.icon ? 24 : 8; anchors.verticalCenter: parent.verticalCenter; text: parent.label; font.pixelSize: 11; color: parent.lit ? parent.tone : root.fg }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.tapped() }
        }
        Chip { label: (root.chat.agent ? root.chat.agent.replace("elyares-", "") : "engineer") + " ▾"; tone: root.agent; lit: true
               icon: root.sprites ? root.sprite(root.chat.agent ? root.chat.agent.replace("elyares-", "") : "engineer", root.chat.busy, 20) : ""
               onTapped: root.menu = root.menu === "agent" ? "" : "agent" }
        Chip { label: (root.chat.model || "modelo") + " ▾"; onTapped: root.menu = root.menu === "model" ? "" : "model" }
        Chip { label: (root.chat.effort || "esfuerzo") + " ▾"; onTapped: root.menu = root.menu === "effort" ? "" : "effort" }
        Chip { label: root.chat.plan ? "plan" : "sin plan"; tone: "#ffd23f"; lit: !!root.chat.plan; onTapped: root.choose("plan", "") }
        Chip { label: "＋ Nueva"; onTapped: root.choose("new", "") }
        Chip { label: "⧉ Otro"; visible: !!root.chat.can_split; onTapped: root.choose("split", "") }
        Text { anchors.verticalCenter: parent.verticalCenter; visible: !!root.chat.context; font.pixelSize: 11; color: root.fg; opacity: 0.6
               text: root.chat.context + " %" }
    }

    // el menú de agentes: la cuadrícula de tarjetas, encima de la línea de estado
    Rectangle {
        visible: root.menu === "agent"
        anchors { left: parent.left; right: parent.right; bottom: status.top; bottomMargin: 4 }
        height: agentPop.height + 16; radius: 12; z: 6
        color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0.98)
        border.width: 1; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
        AgentGrid { id: agentPop; x: 8; y: 8 }
    }

    // el menú abierto (modelo o esfuerzo), encima de la línea de estado
    Rectangle {
        visible: root.menu === "model" || root.menu === "effort"
        anchors { left: parent.left; bottom: status.top; bottomMargin: 4 }
        width: 190; height: menuCol.height + 12; radius: 8
        color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0.97)
        border.width: 1; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
        Column {
            id: menuCol
            x: 6; y: 6; width: parent.width - 12
            Repeater {
                model: root.menu === "agent" ? root.chat.agents : root.menu === "model" ? root.chat.models : root.menu === "effort" ? root.chat.efforts : []
                delegate: Rectangle {
                    width: menuCol.width; height: 26; radius: 5
                    color: hover.containsMouse ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12) : "transparent"
                    Rectangle { visible: root.menu === "agent"; x: 6; y: 9; width: 8; height: 8; radius: 4; color: modelData.accent ? modelData.accent : root.accent }
                    Text { x: root.menu === "agent" ? 22 : 10; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: root.fg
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
        height: Math.min(root.suggest.length, 7) * 24 + 8; radius: 8; z: 5
        color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0.98)
        border.width: 1; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
        ListView {
            id: sugList
            anchors { fill: parent; margins: 4 }
            clip: true; model: root.suggest; currentIndex: Math.min(root.pick, root.suggest.length - 1)
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: Rectangle {
                width: sugList.width; height: 24; radius: 5
                color: index === sugList.currentIndex ? Qt.rgba(root.agent.r, root.agent.g, root.agent.b, 0.22) : "transparent"
                Text { id: sugName; x: 8; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: root.agent
                       text: (chat.sigil || "/") + modelData.name; elide: Text.ElideMiddle; width: Math.min(implicitWidth, parent.width * 0.6) }
                Text { x: sugName.width + 18; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; color: root.fg; opacity: 0.6
                       width: parent.width - x - 8; elide: Text.ElideRight; text: modelData.desc }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.complete(modelData.name); edit.forceActiveFocus() } }
            }
        }
    }

    Rectangle {
        id: field
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Math.min(root.maxInput, Math.max(34, edit.contentHeight + 18)); radius: 6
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
            TextEdit {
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
                Text { visible: !edit.text; color: root.fg; opacity: 0.45; font.pixelSize: 14
                       text: root.chat.busy ? "Claude está trabajando… (Enter lo deja en cola)" : "Escribe · Enter manda · Shift+Enter, otra línea" }
            }
        }
        Rectangle {                                          // cortar el turno en curso
            id: stopBtn
            visible: !!root.chat.busy
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            width: 52; height: 20; radius: 10; color: "#ff4d5e"
            Text { anchors.centerIn: parent; text: "Parar"; color: "white"; font.pixelSize: 11; font.bold: true }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.stop() }
        }
    }

    onVisibleChanged: if (visible) edit.forceActiveFocus()
    function focusInput() { edit.forceActiveFocus() }
}
