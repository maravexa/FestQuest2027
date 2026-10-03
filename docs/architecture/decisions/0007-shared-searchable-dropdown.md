# Shared searchable dropdown

Status: accepted

All runtime dropdown selectors use `shared/ui/themed_dropdown.gd`. It retains the
OptionButton item IDs, metadata, selection and signals so existing consumers keep
their data contracts. Its default custom list supplies per-item text colors,
thumbnail icons and live filtering from the main selector line. Filtering never
changes the backing item order or emits a selection until an item is chosen.
Disabled items and section headings remain non-selectable.

Theme context owns colors and metrics. Hosts may retain responsive font ownership
through `manage_font_size = false` and `refresh_face_metrics()`. Form labels stay
horizontal; constrained rows place the label above the field.
