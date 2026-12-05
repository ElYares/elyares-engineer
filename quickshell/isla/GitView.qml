// El panel Git, como el de la isla de la v2: dónde estás en la cadena de ramas (abuelo ← padre ← rama) y los pasos para
// subir el trabajo (commit, subir, PR, merge). Cada paso con botón pide un segundo clic («¿Seguro?»); «Commit» redacta un
// mensaje con Claude y se commitea con él, se pide otro o se sigue en el chat. Si una rama de la cadena no existe, pregunta
// a cuál va en su lugar. Todo el estado vive en el daemon (`gitpanel.py`): aquí solo se dibuja y se mandan las órdenes.
import QtQuick

Item {
    id: root
    property var git: ({})                  // snap.panels.git
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    property color ok: "#35d07f"
    property color err: "#ff4d5e"
    property color warn: "#ffd23f"
    property color hot: "#ff9f43"
    property bool tech: false
    readonly property string fam: tech ? "JetBrainsMono Nerd Font" : ""
    function sq(r) { return tech ? 0 : r }
    signal order(string name, string text, string target)

    readonly property bool loaded: !!git && git.loaded === true
    readonly property bool inRepo: loaded && !!git.branch
    readonly property var steps: git && git.steps ? git.steps : []
    readonly property var sug: git && git.sug ? git.sug : null
    readonly property bool working: !!git && (git.loading === true || !!git.busy || (!!sug && sug.loading === true))

    component Btn: Rectangle {
        property string label: ""
        property bool lit: false
        property bool primary: false
        signal tapped()
        height: 26; width: Math.max(64, bl.width + 22); radius: root.sq(13)
        color: lit ? Qt.rgba(root.hot.r, root.hot.g, root.hot.b, 0.30) : primary ? root.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.12)
        border.width: root.tech ? 1 : 0; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.22)
        Text { id: bl; anchors.centerIn: parent; font.family: root.fam; font.pixelSize: 12; font.bold: parent.primary || parent.lit
               color: parent.primary && !parent.lit ? "#101318" : root.fg; text: parent.label }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.tapped() }
    }

    Text {                                                    // sin repositorio o aún leyendo
        visible: !root.inRepo
        width: parent.width; wrapMode: Text.Wrap; color: root.fg; opacity: 0.6; font.family: root.fam; font.pixelSize: 13
        text: !root.loaded ? "Leyendo git y gh…" : "Sin proyecto con git a la vista. Abre un chat o elige una sesión en un repositorio."
    }

    Flickable {
        id: scroller
        visible: root.inRepo
        anchors.fill: parent
        clip: true; contentWidth: width; contentHeight: col.height + 6
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        Rectangle {                                            // la barra: dice que hay más abajo
            visible: scroller.contentHeight > scroller.height + 1
            x: parent.width - 4; width: 3; radius: 1.5; color: root.fg; opacity: 0.35
            y: scroller.visibleArea.yPosition * scroller.height; height: Math.max(16, scroller.visibleArea.heightRatio * scroller.height)
        }
        Column {
            id: col
            width: scroller.width - (scroller.contentHeight > scroller.height + 1 ? 8 : 0)
            spacing: 6

            Item {                                             // abuelo ← padre ← rama de ahora
                width: parent.width; height: 24
                Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 60; elide: Text.ElideRight
                       color: root.fg; font.family: root.fam; font.pixelSize: 13; font.bold: true; textFormat: Text.StyledText
                       text: [root.git.grand, root.git.parent].filter(x => x).map(x => x + "  ←  ").join("")
                             + "<font color='" + root.hot + "'>" + root.git.branch + "</font>" }
                Text { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                       color: root.working ? root.hot : root.fg; opacity: root.working ? 1 : 0.55; font.pixelSize: 14
                       text: root.working ? "…" : "⟳"
                       MouseArea { anchors { fill: parent; margins: -6 } cursorShape: Qt.PointingHandCursor; onClicked: root.order("git_refresh", "", "") } }
            }

            Item {                                             // «¿Seguir aquí o rama nueva?»
                visible: !!root.git.prompt; width: parent.width; height: visible ? 30 : 0
                Text { anchors.verticalCenter: parent.verticalCenter; color: root.fg; opacity: 0.7; font.family: root.fam; font.pixelSize: 12; text: "¿Seguir aquí o rama nueva?" }
                Row { anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 6
                    Btn { label: "Rama nueva…"; onTapped: root.order("git_prompt", "new", "") }
                    Btn { label: "Seguir aquí"; onTapped: root.order("git_prompt", "stay", "") } }
            }

            Column {                                           // una rama de la cadena no existe: ¿a cuál va en su lugar?
                visible: !!root.git.ask; width: parent.width; spacing: 4
                Text { width: parent.width; wrapMode: Text.Wrap; color: root.hot; font.family: root.fam; font.pixelSize: 12
                       text: root.git.ask ? "«" + root.git.ask.missing + "» no existe. ¿A qué rama va en su lugar?" : "" }
                Flow { width: parent.width; spacing: 6
                    Repeater { model: root.git.ask ? root.git.ask.options : []
                               delegate: Btn { label: modelData; onTapped: root.order("git_ask", root.git.ask.missing, modelData) } } }
            }

            Rectangle {                                        // el mensaje de commit sugerido (o el «Redactando…»)
                visible: !!root.sug; width: parent.width; height: visible ? sugCol.height + 18 : 0; radius: root.sq(8)
                color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.07)
                border.width: root.tech ? 1 : 0; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.22)
                Column {
                    id: sugCol
                    x: 10; y: 9; width: parent.width - 20; spacing: 6
                    Text { visible: !!root.sug && root.sug.loading === true; color: root.hot; font.family: root.fam; font.pixelSize: 12; text: "● Redactando el mensaje…" }
                    Text { visible: !!root.sug && !!root.sug.error; width: parent.width; wrapMode: Text.Wrap; color: root.err; font.family: root.fam; font.pixelSize: 12
                           text: root.sug && root.sug.error ? root.sug.error : "" }
                    Text { visible: !!root.sug && !!root.sug.text; width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 6; elide: Text.ElideRight
                           color: root.fg; font.family: root.fam; font.pixelSize: 12
                           text: root.sug && root.sug.text ? root.sug.text.split("\n").filter(l => l.trim() && l.indexOf("Co-Authored-By") < 0).slice(0, 6).join("\n") : "" }
                    Text { visible: !!root.sug && !!root.sug.text; width: parent.width; wrapMode: Text.Wrap; font.family: root.fam; font.pixelSize: 11
                           readonly property bool warn: !!root.sug && ((root.sug.risky || []).length > 0 || (root.sug.lines || 0) > 300)
                           color: warn ? root.hot : root.fg; opacity: warn ? 1 : 0.6
                           text: !root.sug || !root.sug.text ? "" : (root.sug.risky || []).length ? "Fuera del commit (riesgosos): " + root.sug.risky.slice(0, 3).join(", ")
                               : (root.sug.files || []).length + " archivos, " + (root.sug.lines || 0) + " líneas" + ((root.sug.lines || 0) > 300 ? " · pasa de ~300: ¿partirlo?" : "") }
                    Flow { width: parent.width; spacing: 6
                        Btn { visible: !!root.sug && !!root.sug.text; label: root.git.busy === "commit" ? "…" : "Commitear"; primary: true; onTapped: root.order("git_sug", "use", "") }
                        Btn { visible: !!root.sug && !!root.sug.text; label: "Otra"; onTapped: root.order("git_sug", "again", "") }
                        Btn { visible: !!root.sug && !!root.sug.text; label: "Editar en el chat"; onTapped: root.order("git_sug", "edit", "") }
                        Btn { visible: !!root.sug && root.sug.loading !== true; label: root.sug && root.sug.error ? "Cerrar" : "Descartar"; onTapped: root.order("git_sug", "drop", "") } }
                }
            }

            Repeater {                                         // los pasos del flujo
                model: root.steps
                delegate: Item {
                    width: col.width; height: 40
                    readonly property color tone: modelData.state === "done" ? root.ok : modelData.state === "todo" ? root.warn : root.fg
                    readonly property bool dim: modelData.state === "wait" || modelData.state === "na"
                    Text { x: 4; y: 7; font.pixelSize: 14; color: parent.tone; opacity: parent.dim ? 0.5 : 1
                           text: modelData.state === "done" ? "✓" : modelData.state === "todo" ? "○" : modelData.state === "na" ? "–" : "·" }
                    Text { x: 26; y: 4; width: parent.width - 26 - 118; elide: Text.ElideRight; color: root.fg; opacity: parent.dim ? 0.55 : 1
                           font.family: root.fam; font.pixelSize: 13; font.bold: !parent.dim; text: modelData.label }
                    Text { x: 26; y: 22; width: parent.width - 26 - 118; elide: Text.ElideRight; color: root.fg; opacity: 0.6
                           font.family: root.fam; font.pixelSize: 11; text: modelData.note }
                    Btn {
                        visible: !!modelData.go
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: 110; lit: !!modelData.confirm
                        label: modelData.pending ? "…" : modelData.confirm ? "¿Seguro?" : modelData.go
                        onTapped: root.order("git_step", modelData.key, "")
                    }
                }
            }

            Text {                                             // lo que dijo la última orden, o la pista de la cadena
                width: parent.width; wrapMode: Text.Wrap; font.family: root.fam; font.pixelSize: 11
                visible: !!root.git.result || root.git.declared === false
                color: root.git.result ? (root.git.result.ok ? root.ok : root.err) : root.fg
                opacity: root.git.result ? 1 : 0.55
                text: root.git.result ? root.git.result.text : "Sin cadena en CLAUDE.md. Añade: «Flujo de git: main ← develop ← v2 ← v2-<tema>»"
            }
        }
    }
}
