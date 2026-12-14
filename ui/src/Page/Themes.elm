module Page.Themes exposing (view)

{-| How this app looks, and the themes KDE uses for the rest of the desktop.
-}

import Html exposing (Html, button, div, i, span, text)
import Html.Attributes as A exposing (attribute, class)
import Html.Events exposing (onClick)
import Model exposing (..)
import Theme exposing (Look)
import Types exposing (..)
import Ui


view : Model -> Snapshot -> Html Msg
view model snapshot =
    div []
        [ Ui.section "This app"
            [ div [ class "looks", attribute "role" "group", attribute "aria-label" "App colours" ]
                (List.map (colours model.look) Theme.colours)
            , Ui.field "Accent"
                ""
                [ div [ class "swatches", attribute "role" "group", attribute "aria-label" "Accent" ]
                    (List.map (accent model.look) Theme.accents)
                ]
            ]
        , Ui.section "Desktop" (desktop snapshot.appearance)
        ]


colours : Look -> ( String, String ) -> Html Msg
colours look ( id, name ) =
    button
        [ class "look"
        , A.type_ "button"
        , pressed (look.colours == id)
        , onClick (SetLook { look | colours = id })
        ]
        [ div [ class "look-window", attribute "data-colours" id ]
            [ div [ class "look-rail" ] []
            , div [ class "look-page" ] [ i [] [], i [] [], i [] [] ]
            ]
        , span [] [ text name ]
        ]


accent : Look -> ( String, String ) -> Html Msg
accent look ( id, name ) =
    button
        [ class "swatch"
        , A.type_ "button"
        , A.title name
        , attribute "aria-label" name
        , attribute "data-accent" id
        , pressed (look.accent == id)
        , onClick (SetLook { look | accent = id })
        ]
        []


pressed : Bool -> Html.Attribute msg
pressed isPressed =
    attribute "aria-pressed"
        (if isPressed then
            "true"

         else
            "false"
        )


desktop : AppearanceState -> List (Html Msg)
desktop appearance =
    let
        named =
            List.map (\item -> ( item.id, item.name ))

        plain =
            List.map (\item -> ( item, item ))
    in
    [ Ui.field "Global theme"
        "May also reset your panel layout"
        [ Ui.select "Global theme" appearance.currentLookandfeel (named appearance.lookandfeel) SetLookandfeel ]
    , Ui.field "Colour scheme"
        ""
        [ Ui.select "Colour scheme" appearance.currentColorScheme (plain appearance.colorSchemes) SetColorScheme ]
    , Ui.field "Plasma style"
        ""
        [ Ui.select "Plasma style" appearance.currentDesktopTheme (plain appearance.desktopThemes) SetDesktopTheme ]
    , Ui.field "Icons"
        ""
        [ Ui.select "Icons" appearance.currentIconTheme (plain appearance.iconThemes) SetIconTheme ]
    , Ui.field "Cursor"
        ""
        [ Ui.select "Cursor" appearance.currentCursorTheme (named appearance.cursorThemes) SetCursorTheme ]
    ]
