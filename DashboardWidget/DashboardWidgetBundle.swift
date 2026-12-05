import SwiftUI
import WidgetKit

@main
struct DashboardWidgets: WidgetBundle {
    var body: some Widget {
        DashboardWidget()
        SmallWeatherWidget()
        MediumWeatherWidget()
        LargeWeatherWidget()
        ExtraLargeWeatherWidget()
        DetailedWeatherWidget()
    }
}
