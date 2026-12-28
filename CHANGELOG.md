# Changelog

## 1.0.1 - 2026-12-28

- Clicking a feature highlights the whole shape. Before, a large shape was highlighted only inside the map tile that was clicked.
- A line stops at a position that cannot be drawn and continues after it. Before, the two sides were joined by a stretch that is not in the file. An empty `gx:coord` in a KML track is a gap too. Polygons are unchanged.
- When most of a file's positions are outside longitude and latitude, such as a file in projected meters, the map says that the coordinates are not supported. The table still lists every feature.
- Cut, Copy, and Select All are back in the Edit menu. ⌘V still pastes GeoJSON.
- Show on Map is unavailable for a feature that has no geometry.
- The temporary file behind a paste is deleted when its window shows something else or closes. Files left by a crash are deleted at the next launch.
- A file dropped on the window does not replace something opened or pasted after the drop.
- The welcome screen fits the smallest window with room above and below.
- The table opens quickly for files with more than 1,000 features. It draws only the rows near the view. Select All and Copy still copy every row, as tab-separated text. Smaller tables are unchanged.
- New app icon, with an orange handle and the map behind the magnifier. It fills the same space as other Mac icons at every size. Finder shows the same drawing on GeoJSON, KML, KMZ, and GPX files, without the white border.
- When Quick Look cannot reach the basemap, the chip says "See the map in GeoPeek". The app, and a basemap server error in Quick Look, still say "Basemap unavailable".
- MapLibre GL JS is 5.24.2.

## 1.0.0 - 2026-12-15

- The Help menu opens Acknowledgements, the privacy policy, and the support page. Acknowledgements shows the bundled third-party notices as plain text. About GeoPeek shows one short centered credit. The full license text ships in the app as ThirdPartyNotices.txt.
- Map attribution stays expanded. The compact control is left as MapLibre creates it.
- System Settings lists the extensions as GeoPeek Preview and GeoPeek Thumbnail.
- Long feature names in the map popup stay clear of the close button. Each property value wraps beside it. The app and Quick Look use the same page.
- The app records its App Store category, copyright, and encryption flag. `scripts/release-mas.sh` builds the Mac App Store package from this same version. The Developer ID disk image is unchanged.

## 0.4.1 - 2026-11-23

- The GeoPeek menu, just below About GeoPeek, and the welcome screen offer a Set as Default… command. macOS asks for each of GeoJSON, KML, KMZ, and GPX that GeoPeek does not already open, and GeoPeek becomes the default only if those prompts are approved. The action is unavailable when GeoPeek is already the default for all four. The handler rank stays Alternate.
- Opening another file, or leaving the file, while it is still loading keeps the window on the latest request. The earlier result is discarded and is not added to Recents. Reading the file and preparing the preview run off the main thread, so a large file does not freeze the window.
- Paste from Clipboard chooses Pasted.geojson or Pasted.json off the main thread, and writes that temporary file there too. A paste still in progress does not replace a different file opened or dropped after it, and stays out of Recents. Closing the window during that write may let the write finish; the temporary file is then deleted.
- A coordinate that is not a real number, or a latitude outside -90 to 90, or a longitude outside -540 to 540, is left out of a KML, KMZ, or GPX file. A longitude past -180 to 180 is kept, up to 540. An elevation that is not a real number is left out. Those positions are removed from the GeoJSON data sent to the map, not from the GeoJSON file. A feature with nothing left to draw keeps its properties and has no geometry. An empty FeatureCollection still opens.
- Opening a KMZ file unpacks its KML document and leaves the other files in the archive packed. A KML document that expands past the size the archive declares is Not Valid.
- MapLibre GL JS is 5.24.1.

## 0.4.0

- Clear Recents keeps the same space under the divider and has more space above the window's bottom edge, so the label clears the rounded corner.
- Remove from Recents removes that file only. The other recent files stay in the same order, with the same open times, in File > Open Recent and on the welcome screen. Clear Recents still clears the whole list.
- The welcome hint about pressing Space on a file in Finder wraps, so the whole sentence is visible.
- GeoPeek requires macOS 15.0 or later.
- Windows are not restored. Opening GeoPeek shows the welcome window. Opening a file from Finder shows that file. Windows left open by Quit or a crash stay closed, including state saved by an older build.
- A KML or KMZ file that only contains network links or image overlays shows Nothing to Preview in the app and in Quick Look, and opening it is added to Recents. An empty or broken file still shows Not Valid and is left out of Recents.
- A KMZ file whose only KML document is inside a folder is opened. A KML file at the root of the archive is still preferred, and `doc.kml` is preferred over other root KML files.
- KML, KMZ, and GPX open in the app and in Quick Look. Each file is converted to GeoJSON and drawn with the existing map, table, and stats. Finder thumbnails use the same GeoPeek icon. File > Open, drag and drop, Finder, and Recents accept the new types. GeoPeek is an alternate handler, so it does not become the default app.
- MapLibre GL JS is 5.24.0. The attribution control starts as the info button. Clicking it shows the MapLibre, OpenFreeMap, OpenMapTiles, and OpenStreetMap credits.
- Opening a file from Finder opens that file in its own window. Other windows keep their files.
- Recently opened files are listed in File > Open Recent and on the left of the welcome screen. Each row shows the name, the path with ~ for the home directory, and when it was opened. Hovering a row shows Remove from Recents and Show in Finder, and the path line names the one under the pointer. Clear Recents sits under the list. A file the app can no longer read returns to the welcome screen.

## 0.3.0

- The published GeoPeek-0.2.0.dmg contains the 0.1.1 app. A second GeoPeek.app, built from the 0.2.0 source, sits beside `Contents` and outside the outer code signature, so installing that disk image runs 0.1.1. `scripts/release.sh` stages the app in a new temporary directory and stops if the sealed bundle has an app outside `Contents`.
- Paste from Clipboard (⌘V) is in this build. It was added in the 0.2.0 source and was missing from the disk image people installed.
- File-controlled GeoJSON text stays inside the map page in the app and in Quick Look (#1).
- The basemap is OpenFreeMap, dark or positron to match the appearance. Geometry keeps drawing on a plain background when the style host is unreachable (#2).
- When the basemap cannot load, a small "Basemap unavailable" chip appears and the reason is logged (subsystem `dev.serifsadi.GeoPeek`, category `basemap`) (#6).
- Quick Look renders JSON that is not GeoJSON as a read-only colored page, and other text as a size-capped dump (#3).
- Finder thumbnails are a static GeoPeek icon. `.geojson` returns the icon without reading the file. `.json` is sniffed for a GeoJSON root type, and anything else keeps the system thumbnail (#4).
- Release builds enable the hardened runtime and are signed with a Developer ID Application certificate. The release script notarizes the app and the disk image.
- GeoPeek is back in Finder's Open With menu as a viewer for `.geojson`. The handler rank is Alternate, so it does not become the default app.
- Upgrading from 0.1.x or 0.2.0 replaces an ad-hoc signature with a Developer ID signature. macOS shows the prompt that GeoPeekExtension differs from previously opened versions, once.

## 0.2.0

- Paste GeoJSON text directly with ⌘V or the welcome screen button. GeoPeek validates the content and displays it on the map.
- The published 0.2.0 disk image actually contained the 0.1.1 app and was removed. 0.3.0 is the first build that ships this feature.

## 0.1.1

- Turkish, CJK, and other non-ASCII characters display correctly in the table view.
- Auto-zoom on row click is replaced with a dedicated "Show on Map" button, so text can be selected and copied.
- Features zoom to center correctly when navigating from the table view.
- The disk image uses a drag-to-Applications layout and a custom background.

## 0.1.0

- Initial release of GeoPeek, a macOS GeoJSON viewer and Quick Look extension.
- The map renders interactively with MapLibre GL, in dark or light mode.
- Map view and table view can be switched, with feature selection.
- Quick Look generates a preview and a thumbnail for `.geojson` files.
- The stats panel shows feature count, geometry types, and bounding box.
- Files open by drag and drop or with ⌘O.
- Invalid GeoJSON files show an error.
