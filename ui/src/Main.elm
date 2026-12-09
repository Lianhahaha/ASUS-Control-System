module Main exposing (main)

import Api
import Browser
import Decode
import Html exposing (..)
import Html.Attributes exposing (class, style, type_, value)
import Html.Events exposing (on, onClick)
import Json.Decode as Json
import Types exposing (..)


type alias Model =
    { state : LoadState
    , busy : Bool
    , error : Maybe String
    , colourTarget : ColourTarget
    }


type ColourTarget
    = Primary
    | Secondary


type LoadState
    = Loading
    | Ready Snapshot
    | Failed String


type Msg
    = GotMessage Json.Value
    | Reload
    | SetAura AuraRequest
    | ChooseColourTarget ColourTarget
    | PresetColour ColourTarget ( Int, Int, Int )


init : () -> ( Model, Cmd Msg )
init _ =
    ( { state = Loading
      , busy = True
      , error = Nothing
      , colourTarget = Primary
      }
    , Api.requestSnapshot
    )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotMessage value ->
            case Json.decodeValue (Json.field "kind" Json.string) value of
                Ok "snapshot" ->
                    case Json.decodeValue (Json.field "data" Decode.snapshot) value of
                        Ok snapshot ->
                            ( { model
                                | state = Ready snapshot
                                , busy = False
                                , error = Nothing
                              }
                            , Cmd.none
                            )

                        Err error ->
                            ( { model
                                | state =
                                    Failed
                                        ("Could not read the system snapshot: "
                                            ++ Json.errorToString error
                                        )
                                , busy = False
                              }
                            , Cmd.none
                            )

                Ok "error" ->
                    case Json.decodeValue (Json.field "message" Json.string) value of
                        Ok message ->
                            let
                                nextState =
                                    case model.state of
                                        Ready _ ->
                                            model.state

                                        _ ->
                                            Failed message
                            in
                            ( { model | state = nextState, busy = False, error = Just message }
                            , Cmd.none
                            )

                        Err error ->
                            ( { model | state = Failed (Json.errorToString error), busy = False }
                            , Cmd.none
                            )

                _ ->
                    ( { model
                        | state = Failed "Unknown message from the Tauri bridge"
                        , busy = False
                      }
                    , Cmd.none
                    )

        Reload ->
            ( { model | state = Loading, busy = True, error = Nothing }, Api.requestSnapshot )

        SetAura request ->
            ( { model | busy = True, error = Nothing }, Api.setAura request )

        ChooseColourTarget target ->
            ( { model | colourTarget = target }, Cmd.none )

        PresetColour target ( red, green, blue ) ->
            case currentAura model of
                Just aura ->
                    commitColour model aura target ( red, green, blue )

                Nothing ->
                    ( model, Cmd.none )


subscriptions : Model -> Sub Msg
subscriptions _ =
    Api.toElm GotMessage


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , subscriptions = subscriptions
        , view = view
        }


view : Model -> Html Msg
view model =
    div [ class "app" ]
        [ viewHeader model.busy
        , case model.state of
            Loading ->
                viewLoading

            Failed message ->
                viewError message

            Ready snapshot ->
                div []
                    [ viewErrorBanner model.error
                    , viewDashboard model snapshot
                    ]
        ]


viewHeader : Bool -> Html Msg
viewHeader busy =
    header [ class "top" ]
        [ div []
            [ h1 [] [ text "ASUS Control System" ]
            , p [ class "subtitle" ]
                [ text "A centralized control center for ASUS laptops on Arch Linux" ]
            ]
        , div [ class "actions" ]
            [ if busy then
                span [ class "busy" ] [ text "Applying…" ]

              else
                text ""
            , button [ class "button", onClick Reload ] [ text "Refresh" ]
            ]
        ]


viewLoading : Html Msg
viewLoading =
    div [ class "card" ]
        [ h2 [] [ text "Reading system state" ]
        , p [ class "muted" ]
            [ text "Connecting to asusd, the KDE display service, and the battery." ]
        ]


viewError : String -> Html Msg
viewError message =
    div [ class "card error" ]
        [ h2 [] [ text "Something went wrong" ]
        , p [] [ text message ]
        , button [ class "button", onClick Reload ] [ text "Try again" ]
        ]


viewErrorBanner : Maybe String -> Html Msg
viewErrorBanner maybeError =
    case maybeError of
        Nothing ->
            text ""

        Just message ->
            div [ class "card error" ]
                [ h2 [] [ text "Last action failed" ]
                , p [] [ text message ]
                ]


viewDashboard : Model -> Snapshot -> Html Msg
viewDashboard model snapshot =
    div []
        [ div [ class "meta" ]
            [ span [ class ("dot " ++ availabilityClass snapshot.capabilities.asusd) ] []
            , text (snapshot.system.product ++ " · " ++ snapshot.system.os)
            , text (" · " ++ snapshot.system.sessionType)
            , text (" · kernel " ++ snapshot.system.kernel)
            ]
        , section [ class "grid" ]
            [ profileCard snapshot.asus
            , keyboardCard model snapshot.asus
            , batteryCard snapshot.battery
            , displayCard snapshot.display
            , chargeCard snapshot.asus
            , armouryCard "GPU mode" (Maybe.andThen .dgpu snapshot.asus)
            , capabilityCard snapshot.capabilities
            , warningsCard snapshot.capabilities.warnings
            ]
        ]


profileCard : Maybe AsusState -> Html Msg
profileCard maybeAsus =
    card "Performance profile"
        (case maybeAsus of
            Nothing ->
                [ muted "asusd is not available" ]

            Just asus ->
                [ div [ class "big" ] [ text asus.profiles.currentLabel ]
                , row ("On AC: " ++ asus.profiles.onAcLabel)
                , row ("On battery: " ++ asus.profiles.onBatteryLabel)
                , chips (List.map (.label >> chip) asus.profiles.choices)
                ]
        )


keyboardCard : Model -> Maybe AsusState -> Html Msg
keyboardCard model maybeAsus =
    card "Keyboard RGB"
        (case Maybe.andThen .aura maybeAsus of
            Nothing ->
                [ muted "Aura is not available" ]

            Just aura ->
                let
                    base =
                        auraRequest aura

                    target =
                        model.colourTarget

                    ( red, green, blue ) =
                        currentColour target model
                in
                [ div [ class "big" ] [ text aura.modeLabel ]
                , div [ class "row" ]
                    [ colourSwatch aura.colour1
                    , text ("  " ++ aura.speed ++ " · " ++ aura.direction)
                    ]
                , div [ class "row label" ] [ text "Effect" ]
                , chips (List.map (auraModeButton base aura.mode) aura.modes)
                , div [ class "colour-editor" ]
                    [ div [ class "colour-preview", style "background" (previewGradient aura target ( red, green, blue )) ] []
                    , div [ class "colour-head" ]
                        [ div [ class "colour-tabs" ]
                            [ colourTab Primary "Primary" target
                            , colourTab Secondary "Secondary" target
                            ]
                        , span [ class "colour-hex" ] [ text (hexOf [ red, green, blue ]) ]
                        ]
                    , rgbSliders target base ( red, green, blue )
                    , div [ class "preset-row" ] (List.map (presetSwatch target) colourPresets)
                    , div [ class "muted small" ]
                        [ text
                            (if sameTarget target Secondary then
                                "Secondary is used by the Breathe effect."

                             else
                                "Primary is used by Static, Breathe, and Pulse."
                            )
                        ]
                    , if aura.mode == 2 || aura.mode == 3 then
                        div [ class "muted small" ] [ text "Rainbow effects ignore the selected colours." ]

                      else
                        text ""
                    ]
                , div [ class "row label" ] [ text "Speed" ]
                , chips (List.map (speedButton base aura.speed) [ "Low", "Med", "High" ])
                , div [ class "row label" ] [ text "Direction" ]
                , chips (List.map (directionButton base aura.direction) [ "Left", "Right" ])
                , div [ class "row label" ] [ text "Brightness" ]
                , chips (List.map (brightnessButton base aura.brightness) (List.range 0 3))
                ]
        )


batteryCard : Maybe BatteryState -> Html Msg
batteryCard maybeBattery =
    card "Battery"
        (case maybeBattery of
            Nothing ->
                [ muted "No battery found" ]

            Just battery ->
                [ div [ class "big" ] [ text (String.fromInt battery.capacity ++ "%") ]
                , row battery.status
                , row
                    (case battery.health of
                        Just health ->
                            "Health " ++ formatPercent health

                        Nothing ->
                            "Health unknown"
                    )
                , row
                    (case battery.cycles of
                        Just cycles ->
                            String.fromInt cycles ++ " cycles"

                        Nothing ->
                            "Cycles unknown"
                    )
                ]
        )


displayCard : DisplayState -> Html Msg
displayCard state =
    card "Display"
        (case state.error of
            Just error ->
                [ muted error ]

            Nothing ->
                List.map displayOutput state.outputs
        )


displayOutput : DisplayOutput -> Html Msg
displayOutput output =
    div [ class "output" ]
        [ div [ class "row" ]
            [ strong [] [ text output.name ]
            , text ("  " ++ output.currentMode)
            ]
        , div [ class "row muted" ]
            [ text
                (String.fromInt (round (output.scale * 100))
                    ++ "% scale · rotation "
                    ++ String.fromInt output.rotation
                )
            ]
        , chips (List.map (.name >> chip) (List.take 8 output.modes))
        , if List.length output.modes > 8 then
            div [ class "muted small" ]
                [ text ("+" ++ String.fromInt (List.length output.modes - 8) ++ " more modes") ]

          else
            text ""
        ]


chargeCard : Maybe AsusState -> Html Msg
chargeCard maybeAsus =
    card "Charge"
        (case maybeAsus of
            Nothing ->
                [ muted "asusd is not available" ]

            Just asus ->
                [ row
                    ("Firmware mode: "
                        ++ Maybe.withDefault "unknown" (Maybe.map .currentLabel asus.charge)
                    )
                , row
                    ("Kernel threshold: "
                        ++ Maybe.withDefault "unknown"
                            (Maybe.map (\val -> String.fromInt val ++ "%") asus.chargeThreshold)
                    )
                , div [ class "muted small" ]
                    [ text "These are separate controls; the effective limit is verified in M3." ]
                , chips (List.map (.label >> chip) (Maybe.withDefault [] (Maybe.map .possible asus.charge)))
                ]
        )


armouryCard : String -> Maybe ArmouryAttr -> Html Msg
armouryCard title maybeAttr =
    card title
        (case maybeAttr of
            Nothing ->
                [ muted "Not available on this machine" ]

            Just attr ->
                [ div [ class "big" ] [ text attr.currentLabel ]
                , chips (List.map (.label >> chip) attr.possible)
                ]
        )


capabilityCard : Capabilities -> Html Msg
capabilityCard capabilities =
    card "Detected"
        [ div [ class "chips" ]
            [ badge "asusd" capabilities.asusd
            , badge "Aura" capabilities.aura
            , badge "KDE display" capabilities.kscreen
            , badge "power-profiles-daemon" capabilities.powerProfilesDaemon
            ]
        ]


warningsCard : List String -> Html Msg
warningsCard warnings =
    if List.isEmpty warnings then
        text ""

    else
        card "Notices" (List.map (\warning -> div [ class "row warn" ] [ text warning ]) warnings)


card : String -> List (Html msg) -> Html msg
card title children =
    div [ class "card" ]
        (h2 [] [ text title ] :: children)


row : String -> Html msg
row value =
    div [ class "row" ] [ text value ]


muted : String -> Html msg
muted value =
    div [ class "muted" ] [ text value ]


chips : List (Html msg) -> Html msg
chips children =
    div [ class "chips" ] children


chip : String -> Html msg
chip label =
    span [ class "chip" ] [ text label ]


badge : String -> Bool -> Html msg
badge label available =
    span [ class ("chip " ++ availabilityClass available) ]
        [ text (label ++ " · " ++ (if available then "available" else "missing")) ]


availabilityClass : Bool -> String
availabilityClass available =
    if available then
        "ok"

    else
        "off"


colourSwatch : List Int -> Html msg
colourSwatch rgb =
    span [ class "swatch", style "background-color" (rgbString rgb) ] []


rgbString : List Int -> String
rgbString rgb =
    "rgb("
        ++ String.fromInt (channel 0 rgb)
        ++ ", "
        ++ String.fromInt (channel 1 rgb)
        ++ ", "
        ++ String.fromInt (channel 2 rgb)
        ++ ")"


channel : Int -> List Int -> Int
channel index rgb =
    Maybe.withDefault 0 (List.head (List.drop index rgb))


formatPercent : Float -> String
formatPercent value =
    String.fromInt (round value) ++ "%"


auraRequest : AuraState -> AuraRequest
auraRequest aura =
    { mode = aura.mode
    , colour1 = aura.colour1
    , colour2 = aura.colour2
    , speed = aura.speed
    , direction = aura.direction
    , brightness = aura.brightness
    }


auraModeButton : AuraRequest -> Int -> AuraMode -> Html Msg
auraModeButton base current mode =
    button
        [ class ("chip action" ++ activeClass (mode.id == current))
        , onClick (SetAura { base | mode = mode.id })
        ]
        [ text mode.label ]


speedButton : AuraRequest -> String -> String -> Html Msg
speedButton base current speed =
    button
        [ class ("chip action" ++ activeClass (speed == current))
        , onClick (SetAura { base | speed = speed })
        ]
        [ text speed ]


directionButton : AuraRequest -> String -> String -> Html Msg
directionButton base current direction =
    button
        [ class ("chip action" ++ activeClass (direction == current))
        , onClick (SetAura { base | direction = direction })
        ]
        [ text direction ]


brightnessButton : AuraRequest -> Int -> Int -> Html Msg
brightnessButton base current level =
    button
        [ class ("chip action" ++ activeClass (level == current))
        , onClick (SetAura { base | brightness = level })
        ]
        [ text (brightnessLabel level) ]


brightnessLabel : Int -> String
brightnessLabel level =
    case level of
        0 ->
            "Off"

        1 ->
            "Low"

        2 ->
            "Med"

        3 ->
            "High"

        _ ->
            String.fromInt level


activeClass : Bool -> String
activeClass active =
    if active then
        " active"

    else
        ""


commitColour : Model -> AuraState -> ColourTarget -> ( Int, Int, Int ) -> ( Model, Cmd Msg )
commitColour model aura target ( red, green, blue ) =
    let
        base =
            auraRequest aura

        request =
            case target of
                Primary ->
                    { base | colour1 = [ red, green, blue ] }

                Secondary ->
                    { base | colour2 = [ red, green, blue ] }
    in
    ( { model | busy = True, error = Nothing }, Api.setAura request )


currentAura : Model -> Maybe AuraState
currentAura model =
    case model.state of
        Ready snapshot ->
            Maybe.andThen .aura snapshot.asus

        _ ->
            Nothing


currentColour : ColourTarget -> Model -> ( Int, Int, Int )
currentColour target model =
    case currentAura model of
        Just aura ->
            tupleFromList
                (case target of
                    Primary ->
                        aura.colour1

                    Secondary ->
                        aura.colour2
                )

        Nothing ->
            ( 255, 255, 255 )


setChannel : Int -> Int -> ( Int, Int, Int ) -> ( Int, Int, Int )
setChannel channelIndex value ( red, green, blue ) =
    case channelIndex of
        0 ->
            ( value, green, blue )

        1 ->
            ( red, value, blue )

        _ ->
            ( red, green, value )


tupleFromList : List Int -> ( Int, Int, Int )
tupleFromList rgb =
    ( channel 0 rgb, channel 1 rgb, channel 2 rgb )


tupleToList : ( Int, Int, Int ) -> List Int
tupleToList ( red, green, blue ) =
    [ red, green, blue ]


sameTarget : ColourTarget -> ColourTarget -> Bool
sameTarget left right =
    case ( left, right ) of
        ( Primary, Primary ) ->
            True

        ( Secondary, Secondary ) ->
            True

        _ ->
            False


colourTab : ColourTarget -> String -> ColourTarget -> Html Msg
colourTab value label current =
    button
        [ class ("colour-tab" ++ activeClass (sameTarget value current))
        , onClick (ChooseColourTarget value)
        ]
        [ text label ]


previewGradient : AuraState -> ColourTarget -> ( Int, Int, Int ) -> String
previewGradient aura target ( red, green, blue ) =
    if aura.mode == 1 then
        "linear-gradient(90deg, "
            ++ rgbString aura.colour1
            ++ " 0%, "
            ++ rgbString aura.colour1
            ++ " 45%, "
            ++ rgbString aura.colour2
            ++ " 55%, "
            ++ rgbString aura.colour2
            ++ " 100%)"

    else
        rgbString [ red, green, blue ]


rgbSliders : ColourTarget -> AuraRequest -> ( Int, Int, Int ) -> Html Msg
rgbSliders target base ( red, green, blue ) =
    div [ class "rgb-sliders" ]
        [ rgbRow target base 0 "R" red ( red, green, blue )
        , rgbRow target base 1 "G" green ( red, green, blue )
        , rgbRow target base 2 "B" blue ( red, green, blue )
        ]


rgbRow : ColourTarget -> AuraRequest -> Int -> String -> Int -> ( Int, Int, Int ) -> Html Msg
rgbRow target base channelIndex label current ( red, green, blue ) =
    let
        ( low, high ) =
            case channelIndex of
                0 ->
                    ( rgbString [ 0, green, blue ], rgbString [ 255, green, blue ] )

                1 ->
                    ( rgbString [ red, 0, blue ], rgbString [ red, 255, blue ] )

                _ ->
                    ( rgbString [ red, green, 0 ], rgbString [ red, green, 255 ] )

        onValue valueString =
            let
                value =
                    clamp 0 255 (Maybe.withDefault current (String.toInt valueString))

                ( nextRed, nextGreen, nextBlue ) =
                    setChannel channelIndex value ( red, green, blue )

                request =
                    case target of
                        Primary ->
                            { base | colour1 = [ nextRed, nextGreen, nextBlue ] }

                        Secondary ->
                            { base | colour2 = [ nextRed, nextGreen, nextBlue ] }
            in
            SetAura request
    in
    div [ class "rgb-row" ]
        [ span [ class ("rgb-label channel-" ++ String.toLower label) ] [ text label ]
        , input
            [ type_ "range"
            , Html.Attributes.min "0"
            , Html.Attributes.max "255"
            , value (String.fromInt current)
            , class "rgb-slider"
            , style "background" ("linear-gradient(90deg, " ++ low ++ ", " ++ high ++ ")")
            , on "change" (Json.map onValue Json.string)
            ]
            []
        , span [ class "rgb-value" ] [ text (String.fromInt current) ]
        ]


colourPresets : List ( String, ( Int, Int, Int ) )
colourPresets =
    [ ( "ASUS orange", ( 255, 66, 0 ) )
    , ( "Red", ( 255, 40, 40 ) )
    , ( "Green", ( 40, 220, 120 ) )
    , ( "Cyan", ( 0, 170, 255 ) )
    , ( "Blue", ( 70, 90, 255 ) )
    , ( "Purple", ( 160, 90, 255 ) )
    , ( "Pink", ( 255, 80, 180 ) )
    , ( "White", ( 255, 255, 255 ) )
    ]


presetSwatch : ColourTarget -> ( String, ( Int, Int, Int ) ) -> Html Msg
presetSwatch target ( name, ( red, green, blue ) ) =
    button
        [ class "preset-swatch"
        , style "background" (rgbString [ red, green, blue ])
        , Html.Attributes.title name
        , onClick (PresetColour target ( red, green, blue ))
        ]
        []


hexOf : List Int -> String
hexOf rgb =
    "#" ++ String.concat (List.map hexByte (List.take 3 rgb))


hexByte : Int -> String
hexByte value =
    let
        clamped =
            clamp 0 255 value
    in
    String.fromList
        [ hexDigit (clamped // 16)
        , hexDigit (modBy 16 clamped)
        ]


hexDigit : Int -> Char
hexDigit value =
    if value < 10 then
        Char.fromCode (48 + value)

    else
        Char.fromCode (87 + value)


hexToRgb : String -> List Int
hexToRgb hex =
    let
        cleaned =
            String.dropLeft 1 hex

        byte index =
            hexPair (String.slice (index * 2) (index * 2 + 2) cleaned)
    in
    [ byte 0, byte 1, byte 2 ]


hexPair : String -> Int
hexPair value =
    case String.toList value of
        [ high, low ] ->
            hexValue high * 16 + hexValue low

        _ ->
            0


hexValue : Char -> Int
hexValue char =
    case Char.toLower char of
        '0' ->
            0

        '1' ->
            1

        '2' ->
            2

        '3' ->
            3

        '4' ->
            4

        '5' ->
            5

        '6' ->
            6

        '7' ->
            7

        '8' ->
            8

        '9' ->
            9

        'a' ->
            10

        'b' ->
            11

        'c' ->
            12

        'd' ->
            13

        'e' ->
            14

        'f' ->
            15

        _ ->
            0
