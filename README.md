# Insomnia: latest Mac build + iPhone widget

Keep your Mac awake for a set time, then adjust that timer from your iPhone.

- **Mac:** One manual switch between saved Wi-Fi and Instant Hotspot. The old automatic hotspot fallback was removed.
- **Widget:** Tap the timer to refresh; use the bottom-left **−** and bottom-right **+** to adjust by one hour. Wi-Fi and hotspot have distinct icons, with feedback in both directions.
- **Mac controls:** Tap the battery for Low Power Mode; the leaf appears beside it. Cleanup asks for confirmation and then returns to the broom on its own.

<img src="extras/ios-widget/widget-preview.png" width="280" alt="Cropped iPhone widget preview">

*Preview shows the earlier centered buttons; the current script moves them toward the corners.*

This is a source snapshot of the customized Mac build. The default branch retains the existing fork. See [widget and relay setup](extras/ios-widget/README.md) for requirements.

## Package a preview

On Apple Silicon, run `./scripts/package-preview.sh ./dist`. It builds the app and bundles it with the install scripts but does not install or modify anything on your Mac. The preview is ad-hoc signed, not notarized, and still uses Insomnia’s existing app identifier. Test it on another Mac or in a VM, not alongside an active installation. Use the [relay setup](extras/ios-widget/README.md) for your own configuration.
