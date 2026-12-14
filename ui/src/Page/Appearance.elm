module Page.Appearance exposing (view)

import Html exposing (Html, button, div, img, span, text)
import Html.Attributes as A exposing (alt, attribute, class, src)
import Html.Events exposing (onClick)
import Html.Lazy exposing (lazy2)
import Model exposing (..)
import Types exposing (..)
import Ui


view : Model -> Snapshot -> Html Msg
view model snapshot =
    let
        appearance =
            snapshot.appearance
    in
    div []
        [ case appearance.error of
            Just message ->
                Ui.empty message

            Nothing ->
                text ""
        , lazy2 wallpaper model.wallpaperTarget appearance
        , Ui.section "Theme" (themes appearance)
        ]


wallpaper : WallpaperTarget -> AppearanceState -> Html Msg
wallpaper target appearance =
    let
        shown =
            24

        current =
            case target of
                DesktopWallpaper ->
                    appearance.currentWallpaper

                LockWallpaper ->
                    appearance.lockWallpaper
    in
    Ui.section "Wallpaper"
        [ div [ class "surfaces" ]
            [ surface target DesktopWallpaper "Desktop" "" appearance.currentWallpaperUrl
            , surface target
                LockWallpaper
                "Lock screen"
                (if appearance.lockWallpaperUrl == Nothing then
                    "Same as desktop"

                 else
                    ""
                )
                (if appearance.lockWallpaperUrl == Nothing then
                    appearance.currentWallpaperUrl

                 else
                    appearance.lockWallpaperUrl
                )
            ]
        , div [ class "library-bar" ]
            [ button [ class "button", onClick (PickWallpaper target) ] [ text "Choose a file…" ]
            , case ( target, appearance.currentWallpaper ) of
                ( LockWallpaper, Just path ) ->
                    button [ class "button quiet", onClick (SetLockWallpaper path) ] [ text "Match the desktop" ]

                _ ->
                    text ""
            , span [ class "library-count" ]
                [ text
                    (if List.length appearance.wallpapers > shown then
                        "Showing " ++ String.fromInt shown ++ " of " ++ String.fromInt (List.length appearance.wallpapers) ++ " installed"

                     else
                        String.fromInt (List.length appearance.wallpapers) ++ " installed"
                    )
                ]
            ]
        , div [ class "library" ] (List.map (tile target current) (List.take shown appearance.wallpapers))
        ]


{-| Desktop and lock screen share one library; the selected surface is the one
a tile applies to.
-}
surface : WallpaperTarget -> WallpaperTarget -> String -> String -> Maybe String -> Html Msg
surface selected target name note maybeUrl =
    button
        [ class "surface"
        , A.type_ "button"
        , attribute "aria-pressed"
            (if selected == target then
                "true"

             else
                "false"
            )
        , onClick (ChooseWallpaperTarget target)
        ]
        [ case maybeUrl of
            Just url ->
                img [ src url, alt "" ] []

            Nothing ->
                div [ class "surface-none" ] [ text "No wallpaper set" ]
        , div [ class "surface-name" ] [ span [] [ text name ], span [ class "field-hint" ] [ text note ] ]
        ]


tile : WallpaperTarget -> Maybe String -> WallpaperItem -> Html Msg
tile target current item =
    button
        [ class "tile"
        , A.type_ "button"
        , A.title item.name
        , attribute "aria-pressed"
            (if Just item.path == current then
                "true"

             else
                "false"
            )
        , onClick
            (case target of
                DesktopWallpaper ->
                    SetWallpaper item.path

                LockWallpaper ->
                    SetLockWallpaper item.path
            )
        ]
        [ case item.previewUrl of
            Just url ->
                img [ src url, alt "", attribute "loading" "lazy" ] []

            Nothing ->
                div [ class "tile-none" ] []
        , span [] [ text item.name ]
        ]


themes : AppearanceState -> List (Html Msg)
themes appearance =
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
