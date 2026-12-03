-- Nothing falls through the band. SketchyBar takes a click only where it draws something, and a
-- click anywhere else lands on macOS's menu bar under it: an app's menus on the left, and its
-- clock on the right, which opens Notification Center, which SketchyBar's windows don't survive.
-- So a strip at each end fills the corner from the screen's edge to the first and last pill, and
-- one layer behind every pill spans between them, all drawn all but invisible. The strips are
-- added before every other item, so each is the outermost on its side.
local L = require("lilac")

for _, side in ipairs({ "left", "right" }) do
  sbar.add("item", "edge." .. side, {
    position = side,
    width = L.edge,
    icon = { drawing = false },
    label = { drawing = false },
    background = { drawing = true, color = 0x01000000, height = 40, corner_radius = 0 },
  })
end

-- The layer behind everything: a bracket of the two strips spans the whole band.
sbar.add("bracket", "edge.band", { "edge.left", "edge.right" }, {
  background = { drawing = true, color = 0x01000000, height = 40, corner_radius = 0 },
})
