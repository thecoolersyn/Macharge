import SwiftUI
import AppKit

// Lucide icons (ISC License) — https://lucide.dev

struct LucideIcon: View {
    let name: String
    var size: CGFloat = 16
    var color: Color = FlowTheme.textSecondary

    var body: some View {
        Group {
            if let image = LucideIcon.images[name] {
                Image(nsImage: image)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "circle")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
        }
        .frame(width: size, height: size)
        .foregroundStyle(color)
    }

    static let images: [String: NSImage] = {
        var result: [String: NSImage] = [:]
        for (name, svg) in svgStrings {
            guard let data = svg.data(using: .utf8), let image = NSImage(data: data) else { continue }
            image.isTemplate = true
            image.size = NSSize(width: 24, height: 24)
            result[name] = image
        }
        return result
    }()

    private static let svgStrings: [String: String] = [
        "battery-charging": "<svg class='lucide lucide-battery-charging' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='m11 7-3 5h4l-3 5' /><path d='M14.856 6H16a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-2.935' /><path d='M22 14v-4' /><path d='M5.14 18H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h2.936' /></svg>",
        "fan": "<svg class='lucide lucide-fan' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M10.827 16.379a6.082 6.082 0 0 1-8.618-7.002l5.412 1.45a6.082 6.082 0 0 1 7.002-8.618l-1.45 5.412a6.082 6.082 0 0 1 8.618 7.002l-5.412-1.45a6.082 6.082 0 0 1-7.002 8.618z' /><path d='M12 12v.01' /></svg>",
        "stethoscope": "<svg class='lucide lucide-stethoscope' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M11 2v2' /><path d='M5 2v2' /><path d='M5 3H4a2 2 0 0 0-2 2v4a6 6 0 0 0 12 0V5a2 2 0 0 0-2-2h-1' /><path d='M8 15a6 6 0 0 0 12 0v-3' /><circle cx='20' cy='10' r='2' /></svg>",
        "settings": "<svg class='lucide lucide-settings' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M9.671 4.136a2.34 2.34 0 0 1 4.659 0 2.34 2.34 0 0 0 3.319 1.915 2.34 2.34 0 0 1 2.33 4.033 2.34 2.34 0 0 0 0 3.831 2.34 2.34 0 0 1-2.33 4.033 2.34 2.34 0 0 0-3.319 1.915 2.34 2.34 0 0 1-4.659 0 2.34 2.34 0 0 0-3.32-1.915 2.34 2.34 0 0 1-2.33-4.033 2.34 2.34 0 0 0 0-3.831A2.34 2.34 0 0 1 6.35 6.051a2.34 2.34 0 0 0 3.319-1.915' /><circle cx='12' cy='12' r='3' /></svg>",
        "hard-drive": "<svg class='lucide lucide-hard-drive' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M10 16h.01' /><path d='M2.212 11.577a2 2 0 0 0-.212.896V18a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-5.527a2 2 0 0 0-.212-.896L18.55 5.11A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11z' /><path d='M21.946 12.013H2.054' /><path d='M6 16h.01' /></svg>",
        "monitor": "<svg class='lucide lucide-monitor' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><rect width='20' height='14' x='2' y='3' rx='2' /><line x1='8' x2='16' y1='21' y2='21' /><line x1='12' x2='12' y1='17' y2='21' /></svg>",
        "cpu": "<svg class='lucide lucide-cpu' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M12 20v2' /><path d='M12 2v2' /><path d='M17 20v2' /><path d='M17 2v2' /><path d='M2 12h2' /><path d='M2 17h2' /><path d='M2 7h2' /><path d='M20 12h2' /><path d='M20 17h2' /><path d='M20 7h2' /><path d='M7 20v2' /><path d='M7 2v2' /><rect x='4' y='4' width='16' height='16' rx='2' /><rect x='8' y='8' width='8' height='8' rx='1' /></svg>",
        "memory-stick": "<svg class='lucide lucide-memory-stick' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M12 12v-2' /><path d='M12 18v-2' /><path d='M16 12v-2' /><path d='M16 18v-2' /><path d='M2 11h1.5' /><path d='M20 18v-2' /><path d='M20.5 11H22' /><path d='M4 18v-2' /><path d='M8 12v-2' /><path d='M8 18v-2' /><rect x='2' y='6' width='20' height='10' rx='2' /></svg>",
        "zap": "<svg class='lucide lucide-zap' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M15.914 4a1.5 1.5 0 0 0-2.474-1.561l-9 9A1.5 1.5 0 0 0 5.5 14h4.002a.5.5 0 0 1 .471.666L8.086 20a1.5 1.5 0 0 0 2.475 1.56l9-9A1.5 1.5 0 0 0 18.5 10h-3.997a.5.5 0 0 1-.472-.667z' /></svg>",
        "power": "<svg class='lucide lucide-power' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M12 2v10' /><path d='M18.4 6.6a9 9 0 1 1-12.77.04' /></svg>",
        "thermometer": "<svg class='lucide lucide-thermometer' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M14 4v10.54a4 4 0 1 1-4 0V4a2 2 0 0 1 4 0' /></svg>",
        "gauge": "<svg class='lucide lucide-gauge' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='m12 14 4-4' /><path d='M3.34 19a10 10 0 1 1 17.32 0' /></svg>",
        "laptop": "<svg class='lucide lucide-laptop' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M18 5a2 2 0 0 1 2 2v8.526a2 2 0 0 0 .212.897l1.068 2.127a1 1 0 0 1-.9 1.45H3.62a1 1 0 0 1-.9-1.45l1.068-2.127A2 2 0 0 0 4 15.526V7a2 2 0 0 1 2-2z' /><path d='M20.054 15.987H3.946' /></svg>",
        "plug": "<svg class='lucide lucide-plug' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M12 22v-5' /><path d='M15 8V2' /><path d='M17 8a1 1 0 0 1 1 1v4a4 4 0 0 1-4 4h-4a4 4 0 0 1-4-4V9a1 1 0 0 1 1-1z' /><path d='M9 8V2' /></svg>",
        "activity": "<svg class='lucide lucide-activity' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M22 12h-2.48a2 2 0 0 0-1.93 1.46l-2.35 8.36a.25.25 0 0 1-.48 0L9.24 2.18a.25.25 0 0 0-.48 0l-2.35 8.36A2 2 0 0 1 4.49 12H2' /></svg>",
        "sliders-horizontal": "<svg class='lucide lucide-sliders-horizontal' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M10 5H3' /><path d='M12 19H3' /><path d='M14 3v4' /><path d='M16 17v4' /><path d='M21 12h-9' /><path d='M21 19h-5' /><path d='M21 5h-7' /><path d='M8 10v4' /><path d='M8 12H3' /></svg>",
        "info": "<svg class='lucide lucide-info' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><circle cx='12' cy='12' r='10' /><path d='M12 16v-4' /><path d='M12 8h.01' /></svg>",
        "palette": "<svg class='lucide lucide-palette' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M12 22a1 1 0 0 1 0-20 10 9 0 0 1 10 9 5 5 0 0 1-5 5h-2.25a1.75 1.75 0 0 0-1.4 2.8l.3.4a1.75 1.75 0 0 1-1.4 2.8z' /><circle cx='13.5' cy='6.5' r='.5' fill='currentColor' /><circle cx='17.5' cy='10.5' r='.5' fill='currentColor' /><circle cx='6.5' cy='12.5' r='.5' fill='currentColor' /><circle cx='8.5' cy='7.5' r='.5' fill='currentColor' /></svg>",
        "rocket": "<svg class='lucide lucide-rocket' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M12 15v5s3.03-.55 4-2c1.08-1.62 0-5 0-5' /><path d='M4.5 16.5c-1.5 1.26-2 5-2 5s3.74-.5 5-2c.71-.84.7-2.13-.09-2.91a2.18 2.18 0 0 0-2.91-.09' /><path d='M9 12a22 22 0 0 1 2-3.95A12.88 12.88 0 0 1 22 2c0 2.72-.78 7.5-6 11a22.4 22.4 0 0 1-4 2z' /><path d='M9 12H4s.55-3.03 2-4c1.62-1.08 5 .05 5 .05' /></svg>",
        "monitor-down": "<svg class='lucide lucide-monitor-down' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M12 13V7' /><path d='m15 10-3 3-3-3' /><rect width='20' height='14' x='2' y='3' rx='2' /><path d='M12 17v4' /><path d='M8 21h8' /></svg>",
        "minimize-2": "<svg class='lucide lucide-minimize-2' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='m14 10 7-7' /><path d='M20 10h-6V4' /><path d='m3 21 7-7' /><path d='M4 14h6v6' /></svg>",
        "refresh-cw": "<svg class='lucide lucide-refresh-cw' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8' /><path d='M21 3v5h-5' /><path d='M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16' /><path d='M8 16H3v5' /></svg>",
        "circle-gauge": "<svg class='lucide lucide-circle-gauge' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M15.6 2.7a10 10 0 1 0 5.7 5.7' /><circle cx='12' cy='12' r='2' /><path d='M13.4 10.6 19 5' /></svg>",
        "battery-full": "<svg class='lucide lucide-battery-full' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M10 10v4' /><path d='M14 10v4' /><path d='M22 14v-4' /><path d='M6 10v4' /><rect x='2' y='6' width='16' height='12' rx='2' /></svg>",
        "package": "<svg class='lucide lucide-package' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='M11 21.73a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73z' /><path d='M12 22V12' /><polyline points='3.29 7 12 12 20.71 7' /><path d='m7.5 4.27 9 5.15' /></svg>",
        "chevron-right": "<svg class='lucide lucide-chevron-right' xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' ><path d='m9 18 6-6-6-6' /></svg>",
    ]
}
