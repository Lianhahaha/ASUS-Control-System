module Page.Overview exposing (view)

{-| The controls that get changed most, with live readings beside them.
-}

import Choices
import Format
import Html exposing (Html, aside, button, dd, div, dl, dt, table, tbody, td, text, th, thead, tr)
import Html.Attributes exposing (attribute, class, disabled)
import Html.Events exposing (onClick)
import Model exposing (..)
import Screen
import Types exposing (..)
import Ui


view : Model -> Snapshot -> Html Msg
view model snapshot =
    div [ class "overview" ]
        [ div []
            [ Ui.section "Quick controls" (controls snapshot)
            , Ui.section "Modes" [ modes model snapshot ]
            ]
        , readings snapshot
        ]


controls : Snapshot -> List (Html Msg)
controls snapshot =
    List.filterMap identity
        [ Maybe.map profileField snapshot.asus
        , Maybe.map (\brightness -> Ui.field "Screen brightness" "" [ Choices.brightness brightness ])
            snapshot.display.brightness
        , Screen.internal snapshot.display.outputs
            |> Maybe.map
                (\output ->
                    Ui.field "Refresh rate" "" [ Ui.choices "Refresh rate" (Screen.refreshChoices output) ]
                )
        , Maybe.andThen .aura snapshot.asus
            |> Maybe.map
                (\aura ->
                    Ui.field "Keyboard backlight" "" [ Choices.backlight aura ]
                )
        , Maybe.andThen .chargeThreshold snapshot.asus
            |> Maybe.map
                (\limit ->
                    Ui.field "Charge limit" "" [ Choices.chargeLimit (Just limit) ]
                )
        , Just
            (Ui.field "Night light"
                ""
                [ Ui.switch "Night light"
                    snapshot.appearance.nightLight.enabled
                    (SetNightLight (not snapshot.appearance.nightLight.enabled)
                        snapshot.appearance.nightLight.temperature
                    )
                ]
            )
        ]


profileField : AsusState -> Html Msg
profileField asus =
    Ui.field "Performance"
        ""
        [ Choices.profile "Performance profile" asus.profiles.current SetProfile asus.profiles.choices ]


type alias Mode =
    { key : String
    , name : String
    , profile : String
    , fastest : Bool
    , backlight : Int
    , chargeLimit : Maybe Int
    }


{-| Mirrors `preset_config` in src-tauri/src/commands.rs.
-}
modeList : List Mode
modeList =
    [ Mode "gaming" "Gaming" "Performance" True 2 Nothing
    , Mode "battery" "Battery" "Quiet" False 0 (Just 80)
    , Mode "silent" "Silent" "Quiet" False 0 Nothing
    ]


modes : Model -> Snapshot -> Html Msg
modes model snapshot =
    let
        active =
            List.head (List.filter (isActive snapshot) modeList)
    in
    table [ class "modes" ]
        [ thead []
            [ tr []
                (List.map (\name -> th [ attribute "scope" "col" ] [ text name ])
                    [ "Mode", "Performance", "Refresh rate", "Keyboard", "Charge limit" ]
                    ++ [ td [] [] ]
                )
            ]
        , tbody [] (List.map (modeRow model.busy active snapshot) modeList)
        ]


modeRow : Bool -> Maybe Mode -> Snapshot -> Mode -> Html Msg
modeRow busy active snapshot mode =
    tr []
        [ th [ attribute "scope" "row" ] [ text mode.name ]
        , td [] [ text mode.profile ]
        , td [] [ text (Format.orUnknown (\rate -> String.fromInt rate ++ " Hz") (targetRate snapshot mode)) ]
        , td [] [ text (Choices.backlightLabel mode.backlight) ]
        , td [] [ text (Maybe.withDefault "Unchanged" (Maybe.map Format.percent mode.chargeLimit)) ]
        , td [ class "modes-action" ]
            [ if active == Just mode then
                div [ class "modes-active" ] [ text "Active" ]

              else
                button
                    [ class "button"
                    , disabled (busy || snapshot.asus == Nothing)
                    , attribute "aria-label" ("Switch to " ++ mode.name ++ " mode")
                    , onClick (ApplyPreset mode.key)
                    ]
                    [ text "Switch" ]
            ]
        ]


{-| The rate the backend would pick: the fastest, or the one nearest 60 Hz.
-}
targetRate : Snapshot -> Mode -> Maybe Int
targetRate snapshot mode =
    let
        rates =
            Screen.internal snapshot.display.outputs
                |> Maybe.map (Screen.refreshRates >> List.map .refresh)
                |> Maybe.withDefault []
    in
    Maybe.map round
        (if mode.fastest then
            List.maximum rates

         else
            List.head (List.sortBy (\rate -> abs (rate - 60)) rates)
        )


isActive : Snapshot -> Mode -> Bool
isActive snapshot mode =
    case snapshot.asus of
        Nothing ->
            False

        Just asus ->
            (asus.profiles.currentLabel == mode.profile)
                && (Maybe.map .brightness asus.aura |> Maybe.map ((==) mode.backlight) |> Maybe.withDefault True)
                && (mode.chargeLimit == Nothing || asus.chargeThreshold == mode.chargeLimit)
                && (currentRate snapshot == targetRate snapshot mode)


currentRate : Snapshot -> Maybe Int
currentRate snapshot =
    Screen.internal snapshot.display.outputs
        |> Maybe.andThen Screen.currentMode
        |> Maybe.map (.refresh >> round)


readings : Snapshot -> Html Msg
readings snapshot =
    aside [ class "readings", attribute "aria-label" "Live readings" ]
        [ dl []
            (List.filterMap identity
                [ Just (reading "CPU" (Format.orUnknown Format.celsius snapshot.health.cpuTemp) Nothing)
                , Just (reading "GPU" (Format.orUnknown Format.celsius snapshot.health.gpuTemp) Nothing)
                , Just (reading "Fan" (Format.orUnknown Format.rpm snapshot.health.fanRpm) Nothing)
                , Maybe.map
                    (\battery ->
                        reading "Battery" (Format.percent battery.capacity) (Just ( battery.capacity, battery.status ))
                    )
                    snapshot.battery
                , Maybe.map (\memory -> usage "Memory" memory.usedBytes memory.totalBytes) snapshot.resources.memory
                , snapshot.resources.storage
                    |> List.filter (\volume -> volume.mount == "/")
                    |> List.head
                    |> Maybe.map (\volume -> usage "Disk" volume.usedBytes volume.totalBytes)
                ]
            )
        ]


usage : String -> Int -> Int -> Html Msg
usage name part whole =
    let
        percent =
            Ui.percentOf part whole
    in
    reading name (Format.percent percent) (Just ( percent, Format.used part whole ))


reading : String -> String -> Maybe ( Int, String ) -> Html Msg
reading name current detail =
    div [ class "reading" ]
        ([ dt [] [ text name ]
         , dd [ class "reading-value" ] [ text current ]
         ]
            ++ (case detail of
                    Just ( percent, note ) ->
                        [ dd [ class "reading-detail" ] [ Ui.meter percent, text note ] ]

                    Nothing ->
                        []
               )
        )

