-- The screen's top corners: a strip at each end of the bar, from the edge to the first and last
-- pill, drawn all but invisible so that it is a window of the bar's and takes the click. Without
-- them a click there could reach macOS's clock under the band, which opens Notification Center,
-- which SketchyBar's windows don't survive. (A layer across the whole band would catch every
-- click, but it takes the pills' hover too.) Added before every other item, so each is the
-- outermost on its side.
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

