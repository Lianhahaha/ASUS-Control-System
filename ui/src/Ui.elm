module Ui exposing
    ( Choice
    , choices
    , empty
    , field
    , meter
    , percentOf
    , section
    , select
    , slider
    , switch
    , value
    )

{-| The controls every page is built from. A page is a list of sections, a
section is a list of fields, and a field is a name on the left with one control
on the right.
-}

import Html exposing (Html, button, div, h2, input, option, output, text)
import Html.Attributes as A exposing (attribute, class)
import Html.Events exposing (on, onClick, onInput, targetValue)
import Json.Decode as Json


section : String -> List (Html msg) -> Html msg
section title body =
    Html.section [ class "section" ] (h2 [] [ text title ] :: body)


{-| A settings row. Pass "" when the name needs no explanation.
-}
field : String -> String -> List (Html msg) -> Html msg
field name hint control =
    div [ class "field" ]
        [ div []
            [ div [ class "field-name" ] [ text name ]
            , if hint == "" then
                text ""

              else
                div [ class "field-hint" ] [ text hint ]
            ]
        , div [ class "field-control" ] control
        ]


value : String -> Html msg
value string =
    div [ class "field-value" ] [ text string ]


empty : String -> Html msg
empty message =
    div [ class "empty" ] [ text message ]


type alias Choice msg =
    { label : String
    , selected : Bool
    , onSelect : msg
    }


choices : String -> List (Choice msg) -> Html msg
choices name items =
    div [ class "choices", attribute "role" "group", attribute "aria-label" name ]
        (List.map
            (\item ->
                button
                    [ class "choice"
                    , A.type_ "button"
                    , attribute "aria-pressed" (boolString item.selected)
                    , onClick item.onSelect
                    ]
                    [ text item.label ]
            )
            items
        )


switch : String -> Bool -> msg -> Html msg
switch name isOn onToggle =
    button
        [ class "switch"
        , A.type_ "button"
        , attribute "role" "switch"
        , attribute "aria-checked" (boolString isOn)
        , attribute "aria-label" name
        , onClick onToggle
        ]
        []


{-| `onDrag` fires for every step. Give `onRelease` as well when writing the
value is too slow to repeat during a drag.

`track` replaces the filled track with a CSS background, for colour and
temperature sliders. Leave it "" for a plain filled track.
-}
slider :
    { name : String
    , min : Int
    , max : Int
    , step : Int
    , current : Int
    , label : String
    , track : String
    , onDrag : String -> msg
    , onRelease : Maybe (String -> msg)
    }
    -> Html msg
slider config =
    let
        fill =
            percentOf (config.current - config.min) (config.max - config.min)

        track =
            if config.track == "" then
                ""

            else
                ";--track:" ++ config.track
    in
    div [ class "slider" ]
        [ input
            ([ A.type_ "range"
            , A.min (String.fromInt config.min)
            , A.max (String.fromInt config.max)
            , A.step (String.fromInt config.step)
            , A.value (String.fromInt config.current)
            , attribute "aria-label" config.name
            , attribute "aria-valuetext" config.label
            , attribute "style" ("--fill:" ++ String.fromInt fill ++ "%" ++ track)
            , onInput config.onDrag
            ]
                ++ (case config.onRelease of
                        Just toMsg ->
                            [ on "change" (Json.map toMsg targetValue) ]

                        Nothing ->
                            []
                   )
            )
            []
        , output [] [ text config.label ]
        ]


select : String -> String -> List ( String, String ) -> (String -> msg) -> Html msg
select name current options toMsg =
    Html.select
        [ class "select"
        , attribute "aria-label" name
        , A.value current
        , on "change" (Json.map toMsg targetValue)
        ]
        (List.map
            (\( id, label ) ->
                option [ A.value id, A.selected (id == current) ] [ text label ]
            )
            options
        )


meter : Int -> Html msg
meter percent =
    div [ class "meter", attribute "aria-hidden" "true" ]
        [ div [ A.style "width" (String.fromInt (clamp 0 100 percent) ++ "%") ] [] ]


percentOf : Int -> Int -> Int
percentOf part whole =
    if whole <= 0 then
        0

    else
        round (toFloat part / toFloat whole * 100)


boolString : Bool -> String
boolString bool =
    if bool then
        "true"

    else
        "false"
