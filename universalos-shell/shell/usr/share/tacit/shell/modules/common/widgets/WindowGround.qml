import QtQuick
import qs.modules.common
import qs.modules.common.functions

// Unified translucent Stratum window backing shared across all native Tacit OS apps.
// `settle` (0 = frosted desktop glass .. 1 = solid darkroom ground) firms up automatically when viewing media.
Rectangle {
    id: root

    property color base: Tacit.windowGround
    property real settle: 0

    color: ColorUtils.transparentize(root.base, Tacit.windowSeeThrough * (1 - Math.max(0, Math.min(1, root.settle))))
}
