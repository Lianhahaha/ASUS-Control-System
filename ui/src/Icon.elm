module Icon exposing (Icon(..), view)

{-| One icon family: 24 px grid, 1.7 px round strokes, no fills.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute)
import Svg
import Svg.Attributes as A


type Icon
    = Home
    | Gauge
    | Keyboard
    | Monitor
    | Picture
    | Battery
    | Chip
    | Refresh
    | Close
    | Warning


view : Icon -> Html msg
view icon =
    Svg.svg
        [ A.viewBox "0 0 24 24"
        , A.fill "none"
        , A.stroke "currentColor"
        , A.strokeWidth "1.7"
        , A.strokeLinecap "round"
        , A.strokeLinejoin "round"
        , attribute "aria-hidden" "true"
        ]
        [ Svg.path [ A.d (path icon) ] [] ]


path : Icon -> String
path icon =
    case icon of
        Home ->
            "M4 11 12 4l8 7v9h-5.5v-6h-5v6H4z"

        Gauge ->
            "M5.6 18.5a9 9 0 1 1 12.8 0M12 13l4-4.5M12 13h.01"

        Keyboard ->
            "M3 6.5h18v11H3zM6.5 10h.01M10 10h.01M13.5 10h.01M17 10h.01M7.5 14h9"

        Monitor ->
            "M3 5h18v11H3zM8 20h8M12 16v4"

        Picture ->
            "M4 5h16v14H4zM4 16l5-5 4 4 2.5-2.5L20 17M15.5 8.8h.01"

        Battery ->
            "M3 8h15v8H3zM21 11v2M6.5 11v2M10 11v2"

        Chip ->
            "M7 7h10v10H7zM10 3.5V7M14 3.5V7M10 17v3.5M14 17v3.5M3.5 10H7M3.5 14H7M17 10h3.5M17 14h3.5"

        Refresh ->
            "M19.5 12a7.5 7.5 0 1 1-2.2-5.3L19.5 9M19.5 4.5V9H15"

        Close ->
            "M6 6l12 12M18 6 6 18"

        Warning ->
            "M12 4 2.8 19.5h18.4zM12 10v4.5M12 17h.01"
