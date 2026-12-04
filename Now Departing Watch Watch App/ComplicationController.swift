//
//  ComplicationController.swift
//  Now Departing
//
//  Created by Jonathan Bobrow on 1/31/25.
//

import ClockKit

/// The complications are WidgetKit's now (NowDepartingWatchWidget). All that's left
/// here is telling the watch which widget replaces a ClockKit complication someone
/// already has on a face, so it carries over instead of going blank.
class ComplicationController: NSObject, CLKComplicationDataSource, CLKComplicationWidgetMigrator {
    var widgetMigrator: CLKComplicationWidgetMigrator { self }

    func widgetConfiguration(from complicationDescriptor: CLKComplicationDescriptor) async -> CLKComplicationWidgetMigrationConfiguration? {
        // The widget's own default follows the train last opened, as these did
        CLKComplicationStaticWidgetMigrationConfiguration(
            kind: "NowDepartingComplication",
            extensionBundleIdentifier: "com.move38.Now-Departing.watchkitapp.complications"
        )
    }

    func getCurrentTimelineEntry(for complication: CLKComplication,
                                 withHandler handler: @escaping (CLKComplicationTimelineEntry?) -> Void) {
        handler(nil)
    }

    // The same identifier and families as before, so the watch can match what's on a face
    func getComplicationDescriptors(handler: @escaping ([CLKComplicationDescriptor]) -> Void) {
        handler([
            CLKComplicationDescriptor(
                identifier: "com.yourdomain.nowdeparting.basic",
                displayName: "Now Departing",
                supportedFamilies: [.modularSmall, .graphicCircular, .graphicCorner, .graphicBezel]
            )
        ])
    }
}
