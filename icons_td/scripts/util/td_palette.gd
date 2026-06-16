## TDPalette — the single source of truth for IconsTD's in-world colors.
##
## The play field (TDField) and the Map Editor canvas (TDMapGrid) draw the same board — grid,
## buildable squares, the creep path, and the spawn/base markers — so their colors are defined
## ONCE here and referenced from both, instead of being copy-pasted (and drifting) across the two
## renderers. The vibrant red/green are lifted from the shared menu palette so the in-world markers
## read as boldly as the rest of the UI.
##
## Pure constants (no state); reference as TDPalette.PATH, TDPalette.VIBRANT_RED, etc.
class_name TDPalette

# --- Board / cells ----------------------------------------------------------
const BG: Color = Color(0.06, 0.07, 0.10)          # field backdrop
const GRID: Color = Color(0.16, 0.18, 0.24)        # buildable-cell gridlines
const BUILD: Color = Color(0.12, 0.16, 0.20)       # buildable tower square fill
const PATH: Color = Color(0.28, 0.22, 0.16)        # creep-path square fill
const PATH_EDGE: Color = Color(0.42, 0.34, 0.22)   # creep-path square border

# --- Vibrant markers (shared menu palette) ----------------------------------
const VIBRANT_GREEN: Color = Color("#2ECC71")
const VIBRANT_RED: Color = Color("#E74C3C")
const SPAWN: Color = VIBRANT_GREEN                 # where creeps enter (path entry)
const BASE: Color = VIBRANT_RED                    # the base you defend (path exit)

# --- Field overlays ---------------------------------------------------------
const RANGE: Color = Color(0.45, 0.70, 1.0, 0.30)  # selected-tower range ring
const SLOW: Color = Color(0.45, 0.85, 1.0, 0.10)   # ward slow-bubble fill
const DEFENSE: Color = Color(0.45, 0.85, 1.0)      # DEFENSE-stance tower border / marker
const VALID: Color = Color(0.18, 0.80, 0.44, 0.40) # buildable placement preview
const INVALID: Color = Color(0.91, 0.30, 0.24, 0.40) # blocked placement preview

# --- Editor canvas ----------------------------------------------------------
const HOVER: Color = Color(1.0, 1.0, 1.0, 0.18)    # TDMapGrid hovered-cell wash
