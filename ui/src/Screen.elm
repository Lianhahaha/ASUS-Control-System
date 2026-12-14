module Screen exposing (currentMode, internal, refreshChoices, refreshRates, resolutions)

{-| Questions the pages ask about a display output.
-}

import Model exposing (Msg(..))
import Types exposing (DisplayMode, DisplayOutput)
import Ui


{-| The laptop panel, or the first active display when the lid is closed. This
matches the output the presets change in the backend.
-}
internal : List DisplayOutput -> Maybe DisplayOutput
internal outputs =
    let
        isPanel output =
            output.connected
                && (String.startsWith "eDP" output.name || String.startsWith "LVDS" output.name)
    in
    case List.filter isPanel outputs of
        panel :: _ ->
            Just panel

        [] ->
            List.head (List.filter (\output -> output.connected && output.enabled) outputs)


currentMode : DisplayOutput -> Maybe DisplayMode
currentMode output =
    List.head (List.filter (\mode -> mode.name == output.currentMode) output.modes)


{-| Modes at the current resolution, slowest first, one per whole-number rate.
-}
refreshRates : DisplayOutput -> List DisplayMode
refreshRates output =
    let
        sameResolution mode =
            case currentMode output of
                Just current ->
                    size mode == size current

                Nothing ->
                    True
    in
    output.modes
        |> List.filter sameResolution
        |> List.sortBy (\mode -> -mode.refresh)
        |> preferring (currentMode output)
        |> uniqueBy (\mode -> round mode.refresh)
        |> List.sortBy .refresh


refreshChoices : DisplayOutput -> List (Ui.Choice Msg)
refreshChoices output =
    List.map
        (\mode ->
            { label = String.fromInt (round mode.refresh) ++ " Hz"
            , selected = mode.name == output.currentMode
            , onSelect = SetDisplayMode output.name mode.id
            }
        )
        (refreshRates output)


{-| One mode per resolution, largest first: the current mode where it applies,
otherwise the fastest.
-}
resolutions : DisplayOutput -> List DisplayMode
resolutions output =
    output.modes
        |> List.sortBy (\mode -> ( -(mode.width * mode.height), -mode.refresh ))
        |> preferring (currentMode output)
        |> uniqueBy size
        |> List.sortBy (\mode -> -(mode.width * mode.height))


size : DisplayMode -> ( Int, Int )
size mode =
    ( mode.width, mode.height )


preferring : Maybe a -> List a -> List a
preferring favourite items =
    case favourite of
        Just item ->
            item :: items

        Nothing ->
            items


uniqueBy : (a -> comparable) -> List a -> List a
uniqueBy key items =
    List.foldl
        (\item kept ->
            if List.any (\other -> key other == key item) kept then
                kept

            else
                item :: kept
        )
        []
        items
        |> List.reverse
