import SwiftUI
import DictationCore

enum Page: String, CaseIterable {
    case home = "聽寫", words = "個人詞典", preferences = "設定"
    var icon: String {
        switch self {
        case .home: return "waveform"
        case .words: return "character.book.closed"
        case .preferences: return "slider.horizontal.3"
        }
    }
}

struct Mark: View {
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach([7,15,22,12,17], id: \.self) { height in
                Capsule().fill(.white).frame(width: 3, height: CGFloat(height))
            }
        }
        .frame(width: 38, height: 38)
        .background(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.06)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 11))
    }
}

private struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.08)))
    }
}

struct Dashboard: View {
    @ObservedObject var app: Controller
    @AppStorage("clean") private var clean = true
    @AppStorage("traditional") private var traditional = true
    @AppStorage("language") private var language = Language.mixed.rawValue
    @AppStorage("dictionary") private var dictionary = ""
    @State private var sample = ""
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Mark()
                    Text("Mellow").font(.system(size: 20, weight: .semibold, design: .rounded))
                }.padding(.leading, 8).padding(.bottom, 26)
                ForEach(Page.allCases, id: \.self) { section in
                    Button {
                        withAnimation(reduced ? nil : .easeOut(duration: 0.15)) { app.page = section }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: section.icon).frame(width: 19)
                            Text(section.rawValue)
                        }
                        .font(.system(size: 14, weight: app.page == section ? .semibold : .regular))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).frame(height: 38)
                        .background(.primary.opacity(app.page == section ? 0.075 : 0), in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Label("本機辨識", systemImage: "lock.shield").font(.callout).foregroundStyle(.secondary)
                    .padding(.leading, 10)
            }
            .padding(.horizontal, 15).padding(.top, 54).padding(.bottom, 25)
            .frame(width: 185).background(.regularMaterial)
            Divider()
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(app.page.rawValue).font(.system(size: 25, weight: .bold))
                    Spacer()
                    Circle().fill(app.ready ? Color.mint : .orange).frame(width: 7, height: 7)
                    Text(app.ready ? "準備就緒" : "尚未設定").font(.callout).foregroundStyle(.secondary)
                }
                switch app.page {
                case .home: if app.ready { home } else { setup }
                case .words: words
                case .preferences: preferences
                }
                Spacer(minLength: 0)
                if let message = app.errorMessage {
                    Text(message).font(.caption).foregroundStyle(.orange).lineLimit(2).textSelection(.enabled)
                }
            }
            .padding(.horizontal, 34).padding(.top, 52).padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(width: 780, height: 544).ignoresSafeArea()
    }

    @ViewBuilder private var home: some View {
        HStack(spacing: 22) {
            Text("fn").font(.system(size: 23, weight: .medium, design: .rounded))
                .frame(width: 68, height: 62)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.13)))
                .offset(y: app.phase == .holding && !reduced ? 3 : 0)
                .animation(.easeOut(duration: 0.1), value: app.phase)
            VStack(alignment: .leading, spacing: 8) {
                Text("按住說話，放開輸入").font(.system(size: 18, weight: .semibold))
                Text("輕點 Fn 開始免按住聽寫，再按一次完成。\n按 Esc 可以取消。")
                    .foregroundStyle(.secondary).lineSpacing(3)
            }
        }.padding(6).modifier(Card())
        Text("試著說一句").font(.headline)
        TextEditor(text: $sample).font(.system(size: 16)).scrollContentBackground(.hidden)
            .overlay(alignment: .topLeading) {
                if sample.isEmpty {
                    Text("點這裡試試「明天的 design review 改到下午三點。」").font(.system(size: 15))
                        .padding(.leading, 5).foregroundStyle(.secondary).allowsHitTesting(false)
                }
            }.frame(height: 83).modifier(Card())
            .accessibilityLabel("聽寫測試區")
        HStack {
            Text("最近一次").font(.headline)
            Spacer()
            Button("清除") { app.clearLatest() }.disabled(app.latest.isEmpty || app.phase != .idle)
            Button("複製") { app.copyLatest() }.disabled(app.latest.isEmpty || app.phase != .idle)
        }
        Text(app.latest.isEmpty ? "只暫存最近一段文字，結束 Mellow 就會清除。" : app.latest)
            .foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
    }

    @ViewBuilder private var setup: some View {
        Text("開啟兩項權限並下載模型，就能開始離線聽寫。").foregroundStyle(.secondary)
        VStack(spacing: 16) {
            row("mic", "麥克風", "只在聽寫時收音，不儲存錄音。", app.mic) { app.permission(audio: true) }
            Divider()
            row("keyboard", "輔助使用", "接收 Fn 快捷鍵，將文字輸入目前欄位。", app.trusted) { app.permission(audio: false) }
            Divider()
            model
        }.modifier(Card())
        Text("到「系統設定 → 鍵盤」，把「按下 🌐 鍵」設為「不執行任何動作」，以免同時切換輸入法。")
            .foregroundStyle(.secondary).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        HStack {
            Button("打開鍵盤設定") { openKeyboard() }
            Spacer()
            Button("重新檢查權限") { app.refresh() }
        }
    }

    private func row(_ icon: String, _ title: String, _ detail: String, _ done: Bool,
                     perform: @escaping () -> Void) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 17)).frame(width: 24)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint).font(.title3) }
            else { Button("允許", action: perform) }
        }.frame(minHeight: 48)
    }

    private var model: some View {
        VStack(spacing: 9) {
            HStack(spacing: 13) {
                Image(systemName: "cpu").font(.system(size: 17)).frame(width: 24)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Cohere Transcribe 2 Nano").fontWeight(.medium)
                    Text("0.45B  ·  Core ML  ·  530 MB").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(app.progress != nil ? "取消" : (app.installed ? "驗證檔案" : "下載模型")) { app.fetch() }
                    .disabled(app.phase != .idle)
            }
            if let progress = app.progress {
                HStack {
                    ProgressView(value: progress)
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var words: some View {
        Text("修正常用名字、品牌和專有名詞。每行一組，左邊寫辨識結果，右邊寫要輸出的文字。")
            .foregroundStyle(.secondary).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        TextEditor(text: $dictionary).font(.body.monospaced()).scrollContentBackground(.hidden)
            .overlay(alignment: .topLeading) {
                if dictionary.isEmpty {
                    Text("get hub = GitHub\n麥克書 = MacBook").foregroundStyle(.secondary)
                        .padding(.leading, 5).allowsHitTesting(false)
                }
            }.frame(height: 240).modifier(Card()).accessibilityLabel("自訂詞彙")
        Text("詞典會儲存在這台 Mac，於辨識後套用。").foregroundStyle(.secondary)
    }

    @ViewBuilder private var preferences: some View {
        VStack(spacing: 14) {
            HStack {
                Text("說話語言")
                Spacer()
                Picker("說話語言", selection: $language) {
                    ForEach(Language.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }.labelsHidden().fixedSize()
            }
            Divider()
            HStack {
                Text("將中文轉成繁體")
                Spacer()
                Toggle("將中文轉成繁體", isOn: $traditional).labelsHidden()
            }
            Divider()
            HStack {
                Text("自動整理口頭禪與重複詞")
                Spacer()
                Toggle("自動整理口頭禪與重複詞", isOn: $clean).labelsHidden()
            }
        }.toggleStyle(.switch).modifier(Card())
        model.modifier(Card())
        Text("模型閒置 90 秒後釋放。中英混說時會自動偵測語言，若常用短句，可指定中文或英文。")
            .foregroundStyle(.secondary).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        Button("打開鍵盤設定") { openKeyboard() }
    }

    private func openKeyboard() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
    }
}
