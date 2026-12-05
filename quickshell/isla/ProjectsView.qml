// Los proyectos de ~/develop por workspace: un clic empieza un chat en esa carpeta. Los abiertos en tmux, primero.
import QtQuick

Item {
    id: root
    property bool tech: false                 // «Modo técnico»: esquinas rectas, bordes de 1 px y letra monoespaciada
    readonly property string fam: tech ? "JetBrainsMono Nerd Font" : ""
    function sq(r) { return tech ? 0 : r }
    property var groups: []                 // snap.panels.projects
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    property color ok: "#35d07f"            // los colores de aviso: los pasa la isla (más oscuros sobre un fondo claro)
    property color err: "#ff4d5e"
    property color warn: "#ffd23f"
    property color hot: "#ff9f43"
    property bool showAll: false            // tras reiniciar no queda nada abierto: «todos» es lo útil
    signal pick(string key)

    readonly property var rows: {           // ('h', grupo) y ('p', proyecto) en una sola lista
        var out = []
        var g = root.groups || []
        for (var i = 0; i < g.length; i++) {
            var items = (g[i].items || []).filter(p => root.showAll || p.open || p.claude)
            if (!items.length) continue
            out.push({ head: true, text: g[i].ws, note: g[i].open + "/" + g[i].total })
            for (var j = 0; j < items.length; j++) out.push({ head: false, p: items[j] })
        }
        return out
    }
    function tone(t) { return t === "bad" ? root.err : t === "pass" ? root.ok : t === "flag" ? root.hot : t === "cmd" ? root.accent : root.fg }

    Row {
        id: bar; width: parent.width; height: 24; spacing: 8
        Text { font.family: root.fam; text: "Proyectos"; color: root.fg; font.pixelSize: 14; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
        Text { font.family: root.fam; anchors.verticalCenter: parent.verticalCenter; opacity: 0.6; color: root.fg; font.pixelSize: 12
               text: root.showAll ? "todos" : "abiertos" }
        Rectangle {
            width: toggle.width + 16; height: 22; radius: root.sq(11); color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.10)
            Text { font.family: root.fam; id: toggle; anchors.centerIn: parent; color: root.fg; font.pixelSize: 12; text: root.showAll ? "solo abiertos" : "todos ›" }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.showAll = !root.showAll }
        }
    }
    Text { font.family: root.fam;
        visible: !root.rows.length; y: 40; width: parent.width; color: root.fg; opacity: 0.6; font.pixelSize: 13; wrapMode: Text.Wrap
        text: "Ninguno abierto en tmux. Pulsa «todos ›» para elegir uno."
    }
    ListView {
        y: 32; width: parent.width; height: parent.height - 32; clip: true; spacing: 2
        model: root.rows
        delegate: Item {
            width: ListView.view.width; height: modelData.head ? 26 : 24
            Text { font.family: root.fam;
                visible: modelData.head; anchors.bottom: parent.bottom; color: root.fg; opacity: 0.55; font.pixelSize: 11; font.bold: true
                text: modelData.head ? modelData.text.toUpperCase() + "  " + modelData.note : ""
            }
            Rectangle {
                visible: !modelData.head; anchors.fill: parent; radius: root.sq(6)
                color: hit.containsMouse ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.10) : "transparent"
                Text { font.family: root.fam;                                          // ◆ donde estás · ● abierto · ○ cerrado
                    x: 8; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12
                    color: modelData.head ? root.fg : modelData.p.here ? "#f5c25c" : root.fg; opacity: !modelData.head && modelData.p.open ? 1 : 0.5
                    text: modelData.head ? "" : modelData.p.here ? "◆" : modelData.p.open ? "●" : "○"
                }
                Text { font.family: root.fam; x: 28; width: parent.width - 120; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                       color: root.fg; font.pixelSize: 13; text: modelData.head ? "" : modelData.p.name }
                Text { font.family: root.fam; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                       font.pixelSize: 11; color: modelData.head ? root.fg : root.tone(modelData.p.tone); text: modelData.head ? "" : modelData.p.claude }
                MouseArea { id: hit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.pick(modelData.p.key) }
            }
        }
    }
}
