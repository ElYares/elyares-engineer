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
    signal send(string text)
    signal stop()
    signal choose(string what, string value)   // 'agent' | 'model' | 'effort' | 'plan'

    readonly property bool typing: edit.activeFocus      // la isla no se cierra mientras escribes
    readonly property var entries: chat && chat.entries ? chat.entries : []
    readonly property int maxInput: 140                   // lo que crece la caja (unas 6 líneas) antes de hacer scroll
    readonly property string mono: "JetBrainsMono Nerd Font"
    property string menu: ""                              // el menú abierto de la línea de estado: agent | model | effort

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

    Text {
        visible: !root.entries.length
        color: root.fg; opacity: 0.6; font.pixelSize: 14
        text: "Escribe abajo para hablar con Claude en esta sesión"
    }

    ListView {
        id: list
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: status.top; bottomMargin: 6 }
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
            signal tapped()
            height: 20; width: chipText.width + 16; radius: 10
            color: lit ? Qt.rgba(tone.r, tone.g, tone.b, 0.28) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
            Text { id: chipText; anchors.centerIn: parent; text: parent.label; font.pixelSize: 11; color: parent.lit ? parent.tone : root.fg }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.tapped() }
        }
        Chip { label: (root.chat.agent ? root.chat.agent.replace("elyares-", "") : "engineer") + " ▾"; tone: root.agent; lit: true
               onTapped: root.menu = root.menu === "agent" ? "" : "agent" }
        Chip { label: (root.chat.model || "modelo") + " ▾"; onTapped: root.menu = root.menu === "model" ? "" : "model" }
        Chip { label: (root.chat.effort || "esfuerzo") + " ▾"; onTapped: root.menu = root.menu === "effort" ? "" : "effort" }
        Chip { label: root.chat.plan ? "plan" : "sin plan"; tone: "#ffd23f"; lit: !!root.chat.plan; onTapped: root.choose("plan", "") }
        Text { anchors.verticalCenter: parent.verticalCenter; visible: !!root.chat.context; font.pixelSize: 11; color: root.fg; opacity: 0.6
               text: root.chat.context + " % del contexto" }
    }

    // el menú abierto, encima de la línea de estado
    Rectangle {
        visible: root.menu !== ""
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
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (event.modifiers & Qt.ShiftModifier) return        // Shift+Enter: salto de línea (lo normal)
                        event.accepted = true
                        if (edit.text.trim()) { root.send(edit.text.trim()); edit.text = "" }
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
