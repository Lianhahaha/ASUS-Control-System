module Page.Battery exposing (view)

import Choices
import Format
import Html exposing (Html, button, div, text)
import Html.Attributes exposing (attribute, class, style)
import Html.Events exposing (onClick)
import Model exposing (..)
import Types exposing (..)
import Ui


view : Snapshot -> Html Msg
view snapshot =
    let
        limit =
            Maybe.andThen .chargeThreshold snapshot.asus
    in
    div []
        [ case snapshot.battery of
            Nothing ->
                Ui.section "Charge" [ Ui.empty "No battery was found." ]

            Just battery ->
                charge limit battery snapshot.health.powerWatts
        , Ui.section "Charge limit"
            [ case limit of
                Nothing ->
                    if snapshot.asus == Nothing then
                        div []
                            [ Ui.empty "The charge limit needs the asusd service, which isn't running."
                            , button [ class "button", onClick StartAsusd ] [ text "Start asusd" ]
                            ]

                    else
                        Ui.empty "This laptop doesn't expose a charge limit."

                Just _ ->
                    Ui.field "Stop charging at"
                        "Stopping at 60% or 80% slows battery wear when you're mostly plugged in"
                        [ Choices.chargeLimit limit ]
            ]
        , case snapshot.battery of
            Nothing ->
                text ""

            Just battery ->
                Ui.section "Condition"
                    [ Ui.field "Health"
                        "Capacity left compared with new"
                        [ Ui.value (Format.orUnknown (round >> Format.percent) battery.health) ]
                    , Ui.field "Charge cycles"
                        ""
                        [ Ui.value (cycles battery.cycles) ]
                    ]
        ]


{-| Many ASUS batteries report 0 for "not counted".
-}
cycles : Maybe Int -> String
cycles count =
    case count of
        Just 0 ->
            "Not reported"

        _ ->
            Format.orUnknown String.fromInt count


charge : Maybe Int -> BatteryState -> Maybe Float -> Html Msg
charge limit battery watts =
    let
        capacity =
            clamp 0 100 battery.capacity
    in
    Ui.section "Charge"
        [ div [ class "cell-head" ]
            [ div [ class "cell-value" ] [ text (Format.percent capacity) ]
            , div [] [ text (battery.status ++ draw watts) ]
            ]
        , div [ class "cell", attribute "aria-hidden" "true" ]
            [ div
                [ class
                    (if capacity <= 15 then
                        "cell-fill low"

                     else
                        "cell-fill"
                    )
                , style "width" (Format.percent capacity)
                ]
                []
            , case limit of
                Just percent ->
                    if percent < 100 then
                        div [ class "cell-limit", style "left" (Format.percent percent) ] []

                    else
                        text ""

                Nothing ->
                    text ""
            ]
        , case aboveLimit limit battery of
            Just percent ->
                div [ class "cell-note" ]
                    [ text
                        ("Charging is paused because the battery is above your "
                            ++ Format.percent percent
                            ++ " limit. Unplug to bring it down; the limit doesn't drain the battery."
                        )
                    ]

            Nothing ->
                text ""
        ]


{-| The limit only stops charging, so a battery that was already fuller stays
there while plugged in. Returns the limit when that is what's happening.
-}
aboveLimit : Maybe Int -> BatteryState -> Maybe Int
aboveLimit limit battery =
    case limit of
        Just percent ->
            if battery.capacity > percent && List.member battery.status [ "Not charging", "Full" ] then
                Just percent

            else
                Nothing

        Nothing ->
            Nothing


draw : Maybe Float -> String
draw watts =
    case Maybe.map round watts of
        Just power ->
            if power > 0 then
                ", " ++ String.fromInt power ++ " W"

            else
                ""

        Nothing ->
            ""
