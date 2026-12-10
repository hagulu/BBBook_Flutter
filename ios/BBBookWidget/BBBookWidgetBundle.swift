import SwiftUI
import WidgetKit

@main
struct BBBookWidgetBundle: WidgetBundle {
  var body: some Widget {
    ReadingBookWidget()
    QuickRecordWidget()
  }
}
