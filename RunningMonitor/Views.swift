import ServiceManagement
import SwiftUI

struct Selection: View {
  @Bindable var m: Monitor
  var body: some View {
    Picker("动画关联", selection: $m.settings.selected) {
      ForEach(Metric.allCases) { k in
        Text(k.rawValue + (k == .battery ? "剩余电量" : "使用率")).tag(k)
          .disabled(k == .battery && !m.hasBattery && !m.mock)
      }
    }
  }
}

struct Dashboard: View {
  @Bindable var m: Monitor
  var configure: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("Running Monitor").font(.headline)
        Spacer()
        if m.mock { Text("模拟").foregroundStyle(.orange) }
        Button(action: configure) { Image(systemName: "gearshape") }.help("设置")
      }
      Divider()
      Selection(m: m)
      ForEach(m.settings.order, id: \.self) { title in
        if !m.settings.hidden.contains(title) {
          if let key = Metric(rawValue: title) {
            let data = m.readings[key]
            VStack(alignment: .leading, spacing: 3) {
              HStack {
                Text(title)
                if key == m.settings.selected {
                  Image(systemName: "waveform").foregroundStyle(Color.accentColor).font(.caption)
                }
                Spacer()
                Text(data.map { String(format: "%.1f%%", $0.fraction * 100) } ?? "—")
              }
              ProgressView(value: data?.fraction ?? 0).controlSize(.small)
              if let info = data?.detail, !info.isEmpty {
                Text(info).font(.caption).foregroundStyle(.secondary)
              }
            }
          } else {
            RankingView(m: m, title: title)
          }
        }
      }
      Divider()
      HStack {
        Button("活动监视器") {
          if let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.apple.ActivityMonitor")
          {
            NSWorkspace.shared.open(url)
          }
        }
        Spacer()
        Button("退出") { NSApp.terminate(nil) }
      }
    }
    .buttonStyle(.borderless).monospacedDigit().padding(.horizontal, 12).padding(.vertical, 10)
    .frame(width: 254).fixedSize(
      horizontal: false, vertical: true)
  }
}

struct Preferences: View {
  func quantized(_ value: Binding<Double>) -> Binding<Double> {
    Binding(
      get: { value.wrappedValue },
      set: { x in
        let next = (x * 20).rounded() / 20
        if next != value.wrappedValue { value.wrappedValue = next }
      })
  }
  @Bindable var m: Monitor
  @State private var page = 0
  @State private var measured = 0.0
  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var error = ""
  var body: some View {
    VStack(spacing: 0) {
      Picker("设置页面", selection: $page) {
        Text("动画").tag(0)
        Text("监控面板").tag(1)
        #if DEBUG
          Text("调试").tag(2)
        #endif
      }.labelsHidden().pickerStyle(.segmented).fixedSize().padding(.top, 18)
      if page == 0 {
        Form {
          Section {
            RunnerPicker(library: m.library)
          }
          Section {
            Selection(m: m)
            let k = m.settings.selected
            Toggle(
              "数值越低，动画越快",
              isOn: Binding(
                get: { m.settings.reversed.contains(k) },
                set: {
                  if $0 { m.settings.reversed.insert(k) } else { m.settings.reversed.remove(k) }
                }))
            Toggle("平滑变速", isOn: $m.settings.smooth)
            Slider(value: quantized($m.settings.minimum), in: 0.25...1) {
              Text("最低速度  \(m.settings.minimum, specifier:"%.2f")")
            }
            Slider(value: quantized($m.settings.maximum), in: 1.25...4) {
              Text("最高速度  \(m.settings.maximum, specifier:"%.2f")")
            }
            HStack {
              RunnerPreview(speed: m.speed, runner: m.library.current).frame(width: 52, height: 20)
                .id(m.library.current.frames)
              Text("\(m.speed, specifier:"%.3f") 次循环 / 秒").foregroundStyle(.secondary)
            }
          }
          Section {
            Toggle(
              "登录时启动",
              isOn: Binding(
                get: { login },
                set: { enabled in
                  Task {
                    do {
                      if enabled {
                        try SMAppService.mainApp.register()
                      } else {
                        try await SMAppService.mainApp.unregister()
                      }
                      error = SMAppService.mainApp.status == .requiresApproval ? "请在系统设置中允许登录项" : ""
                    } catch { self.error = error.localizedDescription }
                    login = SMAppService.mainApp.status == .enabled
                  }
                }))
            if !error.isEmpty { Text(error).foregroundStyle(.secondary) }
            Button("恢复动画和面板默认值") {
              m.settings = Settings()
              m.library.selected = Library.defaultID
            }
          }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
      } else if page == 1 {
        VStack(alignment: .leading) {
          Picker("排行榜刷新间隔", selection: $m.settings.rankingSeconds) {
            ForEach(Settings.refreshOptions, id: \.self) { seconds in
              Text("\(seconds) 秒").tag(seconds)
            }
          }.disabled(m.lowPower)
          Text(m.lowPower ? "低电量模式下每 5 秒刷新，动画上限为每秒 1 次。" : "仅在面板展开时刷新。低电量模式下自动切换为 5 秒。")
            .font(.caption).foregroundStyle(.secondary)
          Divider()
          Text("勾选要显示的内容，拖动调整顺序。").foregroundStyle(.secondary)
          List {
            ForEach(m.settings.order, id: \.self) { name in
              HStack {
                Toggle(
                  name,
                  isOn: Binding(
                    get: { !m.settings.hidden.contains(name) },
                    set: {
                      if $0 {
                        m.settings.hidden.remove(name)
                      } else {
                        m.settings.hidden.insert(name)
                      }
                    }))
                Spacer()
                Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
              }.padding(.vertical, 5)
            }.onMove { m.settings.order.move(fromOffsets: $0, toOffset: $1) }
          }
        }.scrollContentBackground(.hidden).padding()
      }
      #if DEBUG
        if page == 2 {
          Form {
            Toggle("使用模拟数据", isOn: $m.mock)
            ForEach(Metric.allCases) { k in
              Slider(
                value: Binding(
                  get: { m.demo[k] ?? 0 }, set: { m.setDemo(k, ($0 * 100).rounded() / 100) }),
                in: 0...1
              ) {
                Text("\(k.rawValue)  \((m.demo[k] ?? 0)*100,specifier:"%.0f")%")
              }.disabled(!m.mock)
            }
            Selection(m: m)
            Toggle("平滑变速", isOn: $m.settings.smooth)
            Text(
              "平滑后  \((m.engine.filtered ?? 0)*100,specifier:"%.1f")%     目标  \(m.speed,specifier:"%.3f") 次/秒"
            )
            Text("图层计时  \(measured,specifier:"%.3f") 次/秒").task {
              while !Task.isCancelled {
                let time = CACurrentMediaTime()
                let start = m.clock?() ?? 0
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                measured = ((m.clock?() ?? start) - start) / (CACurrentMediaTime() - time)
              }
            }
          }.formStyle(.grouped).scrollContentBackground(.hidden)
        }
      #endif
    }.monospacedDigit().frame(width: 480, height: 520).background(
      Color(nsColor: .windowBackgroundColor))
  }
}

struct RunnerPreview: NSViewRepresentable {
  let speed: Double
  let runner: Runner
  func makeNSView(context: Context) -> RunnerView {
    let view = RunnerView(frame: CGRect(x: 0, y: 0, width: 52, height: 20))
    view.show(runner)
    return view
  }
  func updateNSView(_ view: RunnerView, context: Context) { view.play(speed) }
}

struct RankingView: View {
  let m: Monitor
  let title: String
  var body: some View {
    let cpu = title.hasPrefix("CPU")
    let rows = cpu ? m.cpuRows : m.memoryRows
    VStack(alignment: .leading, spacing: 5) {
      Divider()
      Text(title).font(.headline).help("当前用户可读取的图形应用，CPU 每核 100%")
      if rows.isEmpty { Text(m.rankStatus).foregroundStyle(.secondary) }
      ForEach(rows) { row in
        RankingLine(row: row, identity: m.identity(row.id)).equatable()
      }
    }
  }
}

private struct RankingLine: View, Equatable {
  let row: Monitor.Row
  let identity: Monitor.Identity
  nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.row == rhs.row }
  var body: some View {
    HStack {
      Image(nsImage: identity.icon).resizable().frame(width: 16, height: 16)
      Text(identity.name).lineLimit(1)
      Spacer()
      Text(row.value).fixedSize(horizontal: true, vertical: false)
    }
  }
}
