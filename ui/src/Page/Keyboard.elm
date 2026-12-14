module Page.Keyboard exposing (view)

{-| Keyboard lighting. The preview plays the effect that is actually running,
and only the controls that effect responds to are shown.
-}

import Choices
import Html exposing (Html, button, div, text)
import Html.Attributes as A exposing (attribute, class, style)
import Html.Events exposing (onClick)
import Model exposing (..)
import Types exposing (..)
import Ui


view : Model -> Snapshot -> Html Msg
view model snapshot =
    case Maybe.andThen .aura snapshot.asus of
        Nothing ->
            Ui.empty "No controllable keyboard lighting was found. It needs the asusd service and a supported keyboard."

        Just aura ->
            div []
                [ preview aura
                , Ui.section "Lighting" (lighting aura)
                , if (traits aura.mode).colours == 0 then
                    text ""

                  else
                    Ui.section "Colour" (colour model aura)
                ]


type alias Traits =
    { name : String
    , colours : Int
    , speed : Bool
    , direction : Bool
    }


{-| Which settings each asusd effect reads. Unknown effects get everything.
-}
traits : Int -> Traits
traits mode =
    case mode of
        0 ->
            Traits "static" 1 False False

        1 ->
            Traits "breathe" 2 True False

        2 ->
            Traits "cycle" 0 True False

        3 ->
            Traits "wave" 0 True True

        10 ->
            Traits "pulse" 1 False False

        _ ->
            Traits "static" 2 True True


preview : AuraState -> Html Msg
preview aura =
    div
        [ class "keyboard"
        , attribute "role" "img"
        , attribute "aria-label"
            ("Keyboard preview: " ++ aura.modeLabel ++ ", brightness " ++ String.toLower (Choices.backlightLabel aura.brightness))
        , attribute "style"
            ("--c1:"
                ++ rgb aura.colour1
                ++ ";--c2:"
                ++ rgb aura.colour2
                ++ ";--level:"
                ++ level aura.brightness
                ++ ";--period:"
                ++ period aura.speed
            )
        ]
        [ div
            [ class ("keyboard-light " ++ (traits aura.mode).name)
            , A.classList [ ( "reverse", aura.direction == "Left" ) ]
            ]
            []
        ]


level : Int -> String
level brightness =
    case brightness of
        0 ->
            "0"

        1 ->
            "0.45"

        2 ->
            "0.72"

        _ ->
            "1"


period : String -> String
period speed =
    case speed of
        "Low" ->
            "12s"

        "High" ->
            "4s"

        _ ->
            "7s"


lighting : AuraState -> List (Html Msg)
lighting aura =
    let
        base =
            auraRequest aura

        uses =
            traits aura.mode

        option label isSelected request =
            { label = label, selected = isSelected, onSelect = SetAura request }
    in
    [ Ui.field "Brightness" "" [ Choices.backlight aura ]
    , Ui.field "Effect"
        ""
        [ Ui.choices "Effect"
            (List.map
                (\mode -> option mode.label (mode.id == aura.mode) { base | mode = mode.id })
                aura.modes
            )
        ]
    , if uses.speed then
        Ui.field "Speed"
            ""
            [ Ui.choices "Effect speed"
                (List.map
                    (\( label, speed ) -> option label (speed == aura.speed) { base | speed = speed })
                    [ ( "Slow", "Low" ), ( "Medium", "Med" ), ( "Fast", "High" ) ]
                )
            ]

      else
        text ""
    , if uses.direction then
        Ui.field "Direction"
            ""
            [ Ui.choices "Effect direction"
                (List.map
                    (\direction -> option direction (direction == aura.direction) { base | direction = direction })
                    [ "Left", "Right" ]
                )
            ]

      else
        text ""
    ]


colour : Model -> AuraState -> List (Html Msg)
colour model aura =
    let
        hasSecond =
            (traits aura.mode).colours > 1

        target =
            if hasSecond then
                model.colourTarget

            else
                Primary

        current =
            currentColour target model
    in
    [ if hasSecond then
        Ui.field "Editing"
            "Breathe fades between two colours"
            [ Ui.choices "Colour to edit"
                [ { label = "First", selected = target == Primary, onSelect = ChooseColourTarget Primary }
                , { label = "Second", selected = target == Secondary, onSelect = ChooseColourTarget Secondary }
                ]
            ]

      else
        text ""
    , Ui.field "Swatches" "" [ div [ class "swatches" ] (List.map (swatch target current) swatches) ]
    , channelField target current 0 "Red"
    , channelField target current 1 "Green"
    , channelField target current 2 "Blue"
    ]


channelField : ColourTarget -> ( Int, Int, Int ) -> Int -> String -> Html Msg
channelField target current index name =
    let
        ( red, green, blue ) =
            current

        amount =
            channel index [ red, green, blue ]

        at extreme =
            setChannel index extreme current |> tupleRgb
    in
    Ui.field name
        ""
        [ Ui.slider
            { name = name
            , min = 0
            , max = 255
            , step = 1
            , current = amount
            , label = String.fromInt amount
            , track = "linear-gradient(90deg," ++ at 0 ++ "," ++ at 255 ++ ")"
            , onDrag = LiveColour target index
            , onRelease = Nothing
            }
        ]


swatches : List ( String, ( Int, Int, Int ) )
swatches =
    [ ( "Orange", ( 255, 66, 0 ) )
    , ( "Red", ( 255, 40, 40 ) )
    , ( "Green", ( 40, 220, 120 ) )
    , ( "Cyan", ( 0, 170, 255 ) )
    , ( "Blue", ( 70, 90, 255 ) )
    , ( "Purple", ( 160, 90, 255 ) )
    , ( "Pink", ( 255, 80, 180 ) )
    , ( "White", ( 255, 255, 255 ) )
    ]


swatch : ColourTarget -> ( Int, Int, Int ) -> ( String, ( Int, Int, Int ) ) -> Html Msg
swatch target current ( name, value ) =
    button
        [ class "swatch"
        , A.type_ "button"
        , A.title name
        , attribute "aria-label" name
        , attribute "aria-pressed"
            (if value == current then
                "true"

             else
                "false"
            )
        , style "background-color" (tupleRgb value)
        , onClick (PresetColour target value)
        ]
        []


rgb : List Int -> String
rgb channels =
    "rgb("
        ++ String.join "," (List.map (\index -> String.fromInt (channel index channels)) [ 0, 1, 2 ])
        ++ ")"


tupleRgb : ( Int, Int, Int ) -> String
tupleRgb ( red, green, blue ) =
    rgb [ red, green, blue ]
