// --- Module Summary ---
// What: The introduction at first use, and the help with the phone: one question per page, with buttons that stay in place.
// Connects to: IntroWindow.swift, IntroPage.swift (order), AccessPage.swift, PhoneGuide.swift, HistoryChoices.swift, ModelList.swift.
// Phase: 15 — steady buttons and the phone 2026-12-22 (phase 14 base 2026-12-22).
// Decisions: B30/B32; asks before anything is kept, and every answer can be changed later in the settings.
import SwiftUI

struct IntroPages: View {
    static let primary = ["Continue", "Set up my phone", "Connect", "Done", "Start dictating"]
    @ObservedObject var model: SettingsModel
    @ObservedObject var phone: PhoneSettings
    @ObservedObject var service: PhoneService
    @State var page: IntroPage
    let guideOnly: Bool
    let comeBack: () -> Void
    let done: () -> Void
    private var isOn: Bool { if case .on = service.state { return true } else { return false } }
    private var previous: IntroPage? { page.previous(guideOnly: guideOnly, phoneOn: isOn) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let step = page.phoneStep { Text(L("Phone, step %ld of 3", step)).font(.callout).foregroundStyle(.secondary) }
            content
            Spacer(minLength: 0)
            Problem(text: model.problem)
            buttons
        }.padding(28)
        .onChange(of: service.state) { if page == .port, isOn { page = .pair } }
    }
    private var buttons: some View {
        ZStack {
            HStack(spacing: 8) {
                ForEach(IntroPage.dots(guideOnly: guideOnly), id: \.self) {
                    Circle().fill($0 == page.dot(guideOnly: guideOnly) ? Color.primary : Color.secondary.opacity(0.35)).frame(width: 6, height: 6)
                }
            }
            HStack {
                Button(steady: "Back") { previous.map { page = $0 } }.opacity(previous == nil ? 0 : 1).disabled(previous == nil)
                if page == .phone || (page.phoneStep != nil && !guideOnly) { Button(steady: "Skip") { page = .ready } }
                Spacer()
                Button(steady: primaryKey, among: Self.primary, action: advance).keyboardShortcut(.defaultAction).disabled(!canAdvance)
            }
        }
    }
    private var primaryKey: String {
        switch page {
        case .phone: return Self.primary[1]
        case .port: return Self.primary[2]
        case .pair where guideOnly: return Self.primary[3]
        case .ready: return Self.primary[4]
        default: return Self.primary[0]
        }
    }
    private var canAdvance: Bool {
        switch page {
        case .link: return phone.canConnect
        case .port: return service.state != .starting
        default: return true
        }
    }
    private func advance() {
        if page == .port { phone.turn(true); return }   // continues by itself once the connection is there
        if let next = page.next(guideOnly: guideOnly) { page = next } else { done() }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .welcome:
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            Steady("Welcome to %@", AppIdentity.name).font(.title2.bold())
            Steady("Dictate in every app, with Whisper on your own Mac. Your voice and your text never go to a cloud service.")
            Steady("Language of the app").fontWeight(.semibold)
            LanguagePicker(model: model).labelsHidden().pickerStyle(.radioGroup)   // a menu would change width with the chosen language
        case .access:
            title(L("What the app needs from macOS"))
            AccessPage(comeBack: comeBack)
        case .keeping:
            title(L("Do you want to find your dictations again?"))
            Text(L("The app can keep the text of what you dictate, so you can search and copy it later. The sound is not in this list."))
            KeepPicker(model: model)
            if model.values.keepDays != 0 {
                Text(L("In which folder?")).fontWeight(.semibold)
                FolderChoice(model: model)
            }
        case .whisper:
            title(L("Which Whisper model?"))
            Text(L("A larger model makes fewer mistakes and needs more memory while you dictate. This Mac has %@.", SettingsModel.macMemory))
            ModelList(model: model, download: model.download)
            MemoryNote()
        case .phone:
            title(L("Do you also want to dictate with your phone?"))
            Text(L("Your phone becomes the microphone, this Mac recognises the speech. The sound only goes to your own computer."))
            Text(L("Handy when you are away from your desk, or when this Mac has no good microphone. Setting it up takes three steps and you get help with each one."))
            Text(L("You can skip this. It is always there under Settings → Phone.")).foregroundStyle(.secondary)
        case .link:
            title(L("Make this Mac reachable"))
            PhoneLinkStep(phone: phone)
        case .port:
            title(L("Connect"))
            PhonePortStep(phone: phone, service: service)
        case .pair:
            title(L("Pair your phone"))
            PhonePairStep(phone: phone, service: service).onAppear { phone.showKey() }
        case .ready:
            title(L("Ready"))
            Text(L("Put your cursor in a text field and press %@. Speak, and press it again to stop. The text appears where your cursor was.", Shortcut.current.label))
            HStack(spacing: 10) {
                Image(nsImage: StatusIcon.image(recording: false))
                Text(L("You will find everything under this icon in the menu bar."))
            }
        }
    }
    private func title(_ text: String) -> some View { Text(text).font(.title2.bold()) }
}
/// Shown with every choice of a model, because the numbers next to the models look like permanent use.
struct MemoryNote: View {
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "memorychip").foregroundStyle(.secondary)
            Note(L("The model is only in memory while you dictate. After each dictation it is closed and the memory is free again. The rest of the time the app itself uses less than 0.2 GB."))
        }
    }
}
