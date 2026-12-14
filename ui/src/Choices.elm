module Choices exposing (backlight, backlightLabel, brightness, chargeLimit, profile)

{-| Controls that appear on Overview and again on their own page.
-}

import Format
import Html exposing (Html)
import Model exposing (..)
import Types exposing (..)
import Ui


profile : String -> Int -> (Int -> Msg) -> List ProfileChoice -> Html Msg
profile name current toMsg options =
    Ui.choices name
        (options
            |> List.sortBy (\option -> profileRank option.label)
            |> List.map
                (\option ->
                    { label = option.label
                    , selected = option.value == current
                    , onSelect = toMsg option.value
                    }
                )
        )


{-| Slowest to fastest, whatever order the firmware lists them in.
-}
profileRank : String -> Int
profileRank label =
    case label of
        "Low Power" ->
            0

        "Quiet" ->
            1

        "Balanced" ->
            2

        "Performance" ->
            3

        _ ->
            4


backlight : AuraState -> Html Msg
backlight aura =
    let
        base =
            auraRequest aura
    in
    Ui.choices "Keyboard backlight"
        (List.map
            (\level ->
                { label = backlightLabel level
                , selected = level == aura.brightness
                , onSelect = SetAura { base | brightness = level }
                }
            )
            (List.range 0 3)
        )


backlightLabel : Int -> String
backlightLabel level =
    case level of
        0 ->
            "Off"

        1 ->
            "Low"

        2 ->
            "Medium"

        3 ->
            "High"

        _ ->
            String.fromInt level


chargeLimit : Maybe Int -> Html Msg
chargeLimit current =
    Ui.choices "Charge limit"
        (List.map
            (\limit ->
                { label = Format.percent limit
                , selected = current == Just limit
                , onSelect = SetChargeLimit limit
                }
            )
            [ 60, 80, 100 ]
        )


brightness : Int -> Html Msg
brightness current =
    Ui.slider
        { name = "Screen brightness"
        , min = 1
        , max = 100
        , step = 1
        , current = current
        , label = Format.percent current
        , track = ""
        , onDrag = \raw -> LiveBrightness (Maybe.withDefault current (String.toInt raw))
        , onRelease = Nothing
        }
