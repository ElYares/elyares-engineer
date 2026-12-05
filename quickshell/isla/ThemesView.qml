// Los temas de la isla: una muestra por tema (su fondo, su texto y su acento); un clic lo pone. «Omarchy» sigue al
// sistema: la isla toma los colores del tema de Omarchy que haya puesto, y cambia sola cuando él cambia.
import QtQuick

Item {
    id: root
    property bool tech: false                 // «Modo técnico»: esquinas rectas, bordes de 1 px y letra monoespaciada
    readonly property string fam: tech ? "JetBrainsMono Nerd Font" : ""
    function sq(r) { return tech ? 0 : r }
    property var info: ({})                 // snap.panels.theme: { name, items: [{ key, label, bg, fg, accent, light }] }
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    signal pick(string key)
    signal toggleTech()

    readonly property var items: info && info.items ? info.items : []

    Row {
        id: bar; width: parent.width; height: 24; spacing: 8
        Text { font.family: root.fam; text: "Temas"; color: root.fg; font.pixelSize: 14; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
        Text { font.family: root.fam; anchors.verticalCenter: parent.verticalCenter; opacity: 0.6; color: root.fg; font.pixelSize: 12
               text: root.items.length ? root.items.length + " · clic para cambiar" : "cargando…" }
    }
    // «Modo técnico»: esquinas rectas, bordes de 1 px y letra monoespaciada (y el chat con borde fino y títulos en mayúsculas)
    Row {
        anchors { right: parent.right; verticalCenter: bar.verticalCenter }
        spacing: 8
        Text { anchors.verticalCenter: parent.verticalCenter; color: root.fg; font.pixelSize: 12; font.family: root.fam; opacity: root.tech ? 1 : 0.75; text: "Modo técnico" }
        Rectangle {
            width: 34; height: 18; radius: root.sq(9); anchors.verticalCenter: parent.verticalCenter
            color: root.tech ? root.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)
            border.width: root.tech ? 1 : 0; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.3)
            Rectangle { x: root.tech ? parent.width - width - 2 : 2; y: 2; width: 14; height: 14; radius: root.sq(7); color: root.tech ? "#101318" : root.fg
                        Behavior on x { NumberAnimation { duration: 120 } } }
            MouseArea { anchors { fill: parent; margins: -4 } cursorShape: Qt.PointingHandCursor; onClicked: root.toggleTech() }
        }
    }

    // Se adapta al ancho (2 a 4 columnas) y, si no caben todos, se desliza con la rueda o arrastrando.
    Flickable {
        id: scroller
        y: bar.height + 8; width: parent.width; height: parent.height - y
        clip: true; contentWidth: width; contentHeight: grid.height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        Rectangle {                                                    // la barra: dice que hay más abajo
            visible: scroller.contentHeight > scroller.height + 1
            x: parent.width - 4; width: 3; radius: 1.5; color: root.fg; opacity: 0.35
            y: scroller.visibleArea.yPosition * scroller.height; height: Math.max(16, scroller.visibleArea.heightRatio * scroller.height)
        }
    Grid {
        id: grid
        readonly property int cols: Math.max(2, Math.min(4, Math.floor(root.width / 150)))
        width: parent.width - (scroller.contentHeight > scroller.height + 1 ? 8 : 0)
        columns: cols; spacing: 6
        Repeater {
            model: root.items
            delegate: Rectangle {
                readonly property bool current: modelData.key === root.info.name
                width: (grid.width - (grid.cols - 1) * 6) / grid.cols; height: 40; radius: root.sq(10)
                color: modelData.bg
                border.width: current ? 2 : 1
                border.color: current ? modelData.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, hit.containsMouse ? 0.45 : 0.18)
                Rectangle { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 12; height: 12; radius: root.sq(6); color: modelData.accent }
                Text { font.family: root.fam; x: 28; width: parent.width - 28 - 24; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                       color: modelData.fg; font.pixelSize: 12; font.bold: parent.current
                       text: modelData.label.replace(/ \(.*\)$/, "") }
                Text { font.family: root.fam; visible: parent.current; anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                       color: modelData.accent; font.pixelSize: 14; font.bold: true; text: "✓" }
                MouseArea { id: hit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.pick(modelData.key) }
            }
        }
    }
    }
}
