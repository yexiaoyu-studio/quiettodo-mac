import Cocoa
import SwiftUI
import Combine
import Darwin

struct Todo: Codable, Identifiable {
    var id = UUID()
    var text: String
    var color: Int
    var done = false
    var group: UUID?
    var completedAt: Date?
}
struct TaskGroup: Codable, Identifiable {
    var id = UUID()
    var name: String
}
enum GroupPick: Hashable {
    case all, ungrouped, named(UUID)
    func matches(_ id: UUID?) -> Bool {
        switch self { case .all:return true; case .ungrouped:return id == nil; case .named(let g):return id == g }
    }
    var groupID: UUID? {if case .named(let g)=self {return g}; return nil}
}
struct CompletionReport {
    let days: [Date]
    let week: [Todo]
    let today: [Todo]
    let month: [Todo]
    let calendar: Calendar
    init(_ tasks:[Todo], now: Date = Date(), calendar: Calendar = .current) {
        var cal=calendar; cal.firstWeekday=2
        self.calendar=cal
        let startToday=cal.startOfDay(for:now)
        let weekday=(cal.component(.weekday,from:now)+5)%7
        let monday=cal.date(byAdding:.day,value: -weekday,to:startToday)!
        days=(0..<7).compactMap{cal.date(byAdding:.day,value:$0,to:monday)}
        week=tasks.filter{t in t.done && (t.completedAt.map{$0 >= monday && $0 <= now} ?? false)}.sorted{($0.completedAt ?? .distantPast)>($1.completedAt ?? .distantPast)}
        today=week.filter{($0.completedAt ?? .distantPast) >= startToday}
        let monthStart=cal.dateInterval(of:.month,for:now)?.start ?? startToday
        month=tasks.filter{t in t.done && (t.completedAt.map{$0 >= monthStart && $0 <= now} ?? false)}
            .sorted{($0.completedAt ?? .distantPast)>($1.completedAt ?? .distantPast)}
    }
    func tasks(on day:Date) -> [Todo] {week.filter{t in t.completedAt.map{calendar.isDate($0,inSameDayAs:day)} ?? false}}
}

struct Saved: Codable { var tasks: [Todo]; var opacity: Double; var pinned: Bool; var color: Int; var light: Bool?; var frosted: Bool?; var blurRadius: Double?; var hoverExpand: Bool?; var fontSize: Double?; var groups: [TaskGroup]? = nil; var glass: Bool? = nil }
let palette: [Color] = [Color(red:0.84,green:0.86,blue:0.90), Color(red:0.58,green:0.75,blue:1), Color(red:0.65,green:0.58,blue:0.96), Color(red:1,green:0.65,blue:0.73), Color(red:1,green:0.78,blue:0.47), Color(red:0.53,green:0.83,blue:0.69)]

class Store: ObservableObject {
    @Published var tasks: [Todo] = []
    @Published var groups: [TaskGroup] = []
    @Published var glass = true
    @Published var draggingID: UUID?
    @Published var dragGroup: GroupPick?
    @Published var opacity = 0.92
    @Published var pinned = true
    @Published var color = 1
    @Published var light = true
    @Published var frosted = false
    @Published var blurRadius = 6.0
    @Published var blurUnavailable = false
    @Published var hoverExpand = false
    @Published var fontSize = 14.0
    var ink: Color { light ? .black : .white }
    var muted: Color { ink.opacity(light ? 0.62 : 0.60) }
    var accent: Color { light ? Color(red:0.10,green:0.38,blue:0.33) : Color(red:0.57,green:0.80,blue:0.70) }
    var colors: [Color] { light ? [Color(red:0.28,green:0.32,blue:0.38), Color(red:0.13,green:0.38,blue:0.73), Color(red:0.43,green:0.28,blue:0.72), Color(red:0.74,green:0.26,blue:0.42), Color(red:0.62,green:0.37,blue:0.08), Color(red:0.13,green:0.48,blue:0.34)] : palette }
    @Published var error: String?
    let url: URL
    static var defaultDataURL: URL {FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("QuietTodo/tasks.json")}
    init(file: URL? = nil) {
        url = file ?? Store.defaultDataURL
        if FileManager.default.fileExists(atPath:url.path) {
            do { let s = try JSONDecoder().decode(Saved.self,from:Data(contentsOf:url)); tasks=s.tasks; groups=s.groups ?? []; glass=s.glass ?? true; fontSize=[12.0,14.0,16.0].contains(s.fontSize ?? 14) ? (s.fontSize ?? 14) : 14; hoverExpand=s.hoverExpand ?? false; opacity=min(1,max(0.25,s.opacity)); pinned=s.pinned; color=min(5,max(0,s.color)); light=s.light ?? true; frosted=s.frosted ?? false; blurRadius=(s.frosted == false || s.frosted == nil) ? 0 : min(30,max(0,s.blurRadius ?? 6)) }
            catch { self.error = "无法读取已有记录，暂不覆盖：\(error.localizedDescription)" }
        }
    }
    func save() {
        guard error == nil else { return }
        do { try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true); try JSONEncoder().encode(Saved(tasks:tasks,opacity:opacity,pinned:pinned,color:color,light:light,frosted:blurRadius > 0,blurRadius:blurRadius,hoverExpand:hoverExpand,fontSize:fontSize,groups:groups,glass:glass)).write(to:url,options:.atomic) }
        catch { self.error = "保存失败：\(error.localizedDescription)" }
    }
    func add(_ text: String, group: UUID? = nil) { let t=text.trimmingCharacters(in:.whitespacesAndNewlines); guard !t.isEmpty else{return}; tasks.insert(Todo(text:t,color:color,group:group),at:0); color=(color+1)%palette.count; save() }
    func toggle(_ id: UUID, now: Date = Date()) { if let i=tasks.firstIndex(where:{$0.id==id}) {var task=tasks.remove(at:i); task.done.toggle(); task.completedAt=task.done ? now:nil; tasks.insert(task,at:0); save()} }
    func update(_ id: UUID, text: String, color: Int) {if let i=tasks.firstIndex(where:{$0.id==id}) {tasks[i].text=text;tasks[i].color=color;save()} }
    func move(_ id: UUID, to target: UUID, after: Bool) {
        guard id != target, let source=tasks.firstIndex(where:{$0.id==id}),
              let destination=tasks.firstIndex(where:{$0.id==target}), tasks[source].done==tasks[destination].done, tasks[source].group==tasks[destination].group else {return}
        let item=tasks.remove(at:source)
        let index=tasks.firstIndex(where:{$0.id==target})!
        tasks.insert(item,at:index+(after ? 1:0));save()
    }
    @discardableResult func putGroup(_ name:String, editing:UUID?=nil) -> UUID? {
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty,clean.count<=32,!groups.contains(where:{$0.id != editing && $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame}) else{return nil}
        if let editing,let i=groups.firstIndex(where:{$0.id==editing}) {groups[i].name=clean;save();return editing}
        let group=TaskGroup(name:clean);groups.append(group);save();return group.id
    }
    func setGroup(_ id:UUID,_ group:UUID?) {
        guard let index=tasks.firstIndex(where:{$0.id==id}),group == nil || groups.contains(where:{$0.id==group}) else{return}
        tasks[index].group=group;save()
    }
    func removeGroup(_ id:UUID) {
        groups.removeAll{$0.id==id}
        for i in tasks.indices where tasks[i].group==id {tasks[i].group=nil}
        save()
    }
    func addBatch(_ lines:[String],group:UUID?) -> [UUID] {
        let validGroup=group.flatMap{ id in groups.contains(where:{$0.id==id}) ? id:nil }
        guard (2...100).contains(lines.count), lines.allSatisfy({!$0.isEmpty && $0.count <= 2000}) else{return []}
        var items:[Todo]=[]
        for line in lines {
            items.append(Todo(text:line,color:color,group:validGroup))
            color=(color+1)%palette.count
        }
        tasks.insert(contentsOf:items,at:0)
        save()
        return items.map(\.id)
    }
    func undoBatch(_ ids:[UUID]) {
        let batch=Set(ids)
        tasks.removeAll{batch.contains($0.id)}
        save()
    }
    func delete(_ id: UUID) {tasks.removeAll{$0.id==id};save()}
}

enum QuietMark {
    static let template: NSImage? = {
        let image=NSImage(size:NSSize(width:18,height:18))
        for name in ["QuietMarkTemplate","QuietMarkTemplate@2x"] {
            guard let url=Bundle.main.url(forResource:name,withExtension:"png"),
                  let data=try? Data(contentsOf:url),let rep=NSBitmapImageRep(data:data) else{continue}
            rep.size=image.size;image.addRepresentation(rep)
        }
        guard !image.representations.isEmpty else{return nil}
        image.isTemplate=true
        return image
    }()
    @ViewBuilder static func header() -> some View {
        if let image=template {
            Image(nsImage:image).renderingMode(.template).resizable().scaledToFit().frame(width:16,height:16)
                .accessibilityHidden(true)
        } else {
            Image(systemName:"checklist").font(.system(size:13,weight:.medium)).accessibilityHidden(true)
        }
    }
}
struct TaskRow: View {
    let task: Todo
    @ObservedObject var store: Store
    var edit: () -> Void
    @State var hover = false
    var body: some View {
        HStack(alignment:.top,spacing:5) {
            ReorderHandle(task:task,store:store).frame(width:10,height:20).opacity(hover ? 1 : 0.38).help("按住拖动，松开后保存顺序")
            Button { withAnimation(.easeInOut(duration:0.18)){store.toggle(task.id)} } label: {
                Image(systemName:task.done ? "checkmark.circle.fill":"circle").font(.system(size:14,weight:.medium)).foregroundColor(store.colors[min(5,max(0,task.color))]).frame(width:22,height:22).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(task.done ? "恢复为未做" : "标记为已做").help(task.done ? "恢复为未做":"标记为已做")
            Text(task.text).font(.system(size:store.fontSize)).lineSpacing(2).strikethrough(task.done).foregroundColor(store.colors[min(5,max(0,task.color))].opacity(task.done ? 0.62 : 1)).padding(.top,2).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true).onTapGesture(count:2,perform:edit)
            HStack(spacing:8) {
                Button(action:edit){Image(systemName:"pencil")}
                Button {withAnimation {store.delete(task.id)}} label:{Image(systemName:"trash")}
            }.font(.system(size:11)).buttonStyle(.plain).foregroundColor(store.muted).padding(.top,4).opacity(hover ? 1:0).allowsHitTesting(hover).accessibilityHidden(!hover)
        }.opacity(store.draggingID==task.id ? 0.22 : 1).padding(.vertical,6).padding(.horizontal,3).background(RoundedRectangle(cornerRadius:8).fill(store.ink.opacity(hover ? 0.075 : 0))).contentShape(Rectangle()).onHover{hover=$0}
        .contextMenu { Button("编辑",action:edit); Button(task.done ? "恢复为未做":"标记为已做"){store.toggle(task.id)}; Menu("移动到分组") {
            Button("未分组"){store.setGroup(task.id,nil)}
            ForEach(store.groups){g in Button(g.name){store.setGroup(task.id,g.id)}}
        }; Button("删除",role:.destructive){store.delete(task.id)} }
    }
}
struct TitleBarDragArea: NSViewRepresentable {
    class Surface: NSView {
        override func mouseDown(with event: NSEvent){window?.performDrag(with:event)}
    }
    func makeNSView(context: Context) -> NSView {Surface()}
    func updateNSView(_ nsView: NSView,context: Context) {}
}
struct Content: View {
    @ObservedObject var store: Store
    @State var query=""
    @State var tab=0
    @State var input=""
    @State var settings=false
    @State var editing: Todo?
    @State var groupPick = GroupPick.all
    @State var groupEditor: GroupEditorRequest?
    @State var pendingGroupDeletion: TaskGroup?
    @State var stats = false
    @State var showSearch = false
    @State var showColors = false
    @State var batchDraft: BatchDraft?
    @State var lastBatch:[UUID]=[]
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @FocusState var searching: Bool
    @FocusState var adding: Bool
    let pinChanged: () -> Void
    let hide: () -> Void
    var filtered: [Todo] {store.tasks.filter{groupPick.matches($0.group) && (tab==0 || (tab==1 ? !$0.done:$0.done)) && (query.isEmpty || $0.text.localizedCaseInsensitiveContains(query))}}
    var scoped: [Todo] {store.tasks.filter{groupPick.matches($0.group)}}
    func rows(_ tasks: [Todo]) -> some View {
        ForEach(tasks) {task in
            TaskRow(task:task,store:store){editing=task}

        }
    }
    @ViewBuilder var header: some View {
            HStack(spacing:10) {
                QuietMark.header().foregroundColor(store.accent)
                Text("待办").font(.system(size:15,weight:.semibold))

                Spacer(minLength:6)
                Button {store.pinned.toggle();store.save();pinChanged()} label:{Image(systemName:store.pinned ? "pin.fill":"pin").rotationEffect(.degrees(35)).foregroundColor(store.pinned ? store.accent:store.muted)}.help("始终置顶")
                Button {store.hoverExpand.toggle();store.save()} label:{Image(systemName:store.hoverExpand ? "rectangle.topthird.inset.filled":"rectangle")}.help(store.hoverExpand ? "当前：悬停展开，点击改为完整显示":"当前：完整显示，点击改为悬停展开")
                Button {store.light.toggle();store.save()} label:{Image(systemName:store.light ? "moon":"sun.max")}.help(store.light ? "切换深色主题":"切换浅色主题")
                Button {
                    stats=false;settings=false;showSearch.toggle()
                    if showSearch {DispatchQueue.main.async{searching=true}} else {query=""}
                } label:{Image(systemName:"magnifyingglass")}.help("搜索待办（⌘F）").accessibilityLabel("搜索待办").keyboardShortcut("f",modifiers:.command)
                Button {showSearch=false;query="";settings=false;stats.toggle()} label:{
                    StatsGlyph().stroke(style:StrokeStyle(lineWidth:1.25,lineCap:.round,lineJoin:.round))
                        .frame(width:14,height:14).frame(width:23,height:23).contentShape(Rectangle())
                        .foregroundColor(stats ? store.accent:store.ink.opacity(0.7))
                }.help(stats ? "返回待办" : "完成统计").accessibilityLabel(stats ? "返回待办" : "完成统计")
                Button {stats=false;showSearch=false;query="";settings.toggle()} label:{
                    Image(systemName:"slider.horizontal.3").foregroundColor(settings ? store.accent:store.ink.opacity(0.7))
                }.help(settings ? "返回待办":"设置").accessibilityLabel(settings ? "返回待办":"设置")
                Button(action:hide){Image(systemName:"xmark")}.help("收进菜单栏")
            }.buttonStyle(.plain).foregroundColor(store.ink.opacity(0.7)).padding(.horizontal,16).frame(height:40).background(TitleBarDragArea())
    }
    @ViewBuilder var search: some View {
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").foregroundColor(.gray)
                TextField("搜索待办…",text:$query).textFieldStyle(.plain).font(.system(size:store.fontSize-1)).focused($searching)
                if !query.isEmpty {Button {query=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).foregroundColor(.gray)}
            }.padding(.horizontal,10).frame(height:32).background(RoundedRectangle(cornerRadius:8).fill(store.ink.opacity(0.055))).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(searching ? store.accent.opacity(0.55) : Color.clear)).padding(.horizontal,16)
    }
    @ViewBuilder var tabs: some View {
            HStack(spacing:3) {
                ForEach(0..<3) {i in
                    let count = i==0 ? scoped.count:scoped.filter{i==1 ? !$0.done:$0.done}.count
                    Button {withAnimation(.easeInOut(duration:0.16)) {tab=i}} label:{
                        HStack(spacing:5) {
                            Text(["全部","未做","已做"][i])
                            Text("\(count)").font(.system(size:10,weight:.medium)).monospacedDigit().opacity(0.78)
                        }.frame(maxWidth:.infinity).frame(height:26)
                         .background(RoundedRectangle(cornerRadius:6).fill(tab==i ? store.accent.opacity(store.light ? 0.13 : 0.17) : Color.clear))
                         .contentShape(Rectangle())
                    }.buttonStyle(.plain).font(.system(size:12,weight:.medium))
                     .foregroundColor(tab==i ? store.accent : store.muted)
                     .accessibilityAddTraits(tab==i ? .isSelected : [])
                }
            }.padding(3).background(RoundedRectangle(cornerRadius:9).fill(store.ink.opacity(0.035)))
             .padding(.horizontal,16).padding(.top,8).padding(.bottom,8)
    }
    var groupBar: some View {
        HStack(spacing:7) {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:5) {
                    groupChip("所有分组",.all)
                    ForEach(store.groups){g in groupChip(g.name,.named(g.id))}
                    if !store.groups.isEmpty {groupChip("未分组",.ungrouped)}
                }
            }
            Menu {
                Button("新建分组…"){groupEditor=GroupEditorRequest(group:nil)}
                if !store.groups.isEmpty {
                    Menu("管理分组"){
                        ForEach(store.groups){g in Menu(g.name){groupActions(g)}}
                    }
                }
            } label:{Image(systemName:"folder.badge.plus").font(.system(size:13)).frame(width:27,height:23)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("新建或管理分组")
        }.padding(.horizontal,16).padding(.bottom,7)
    }
    func groupChip(_ name:String,_ choice:GroupPick) -> some View {
        Button {
            groupPick=choice
        } label:{
            Text(name).lineLimit(1).font(.system(size:11,weight:groupPick==choice ? .semibold:.medium))
                .padding(.horizontal,9).frame(height:23)
                .background(Capsule().fill(store.dragGroup==choice ? store.accent.opacity(0.32) : (groupPick==choice ? store.accent.opacity(0.14):Color.clear)))
                .background { if choice != .all { GroupDropTarget(choice:choice,store:store) } }
        }.buttonStyle(.plain).foregroundColor(groupPick==choice ? store.accent:store.muted)
          .accessibilityAddTraits(groupPick==choice ? .isSelected:[])
    }
    @ViewBuilder var taskList: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:5) {
                if groupPick == .all && !store.groups.isEmpty {
                    ForEach(store.groups){g in groupSection(g.name,choice:.named(g.id),tasks:filtered.filter{$0.group==g.id},group:g)}
                    let known=Set(store.groups.map(\.id))
                    let loose=filtered.filter{!($0.group.map{known.contains($0)} ?? false)}
                    groupSection("未分组",choice:.ungrouped,tasks:loose,group:nil)
                } else if let id=groupPick.groupID,let g=store.groups.first(where:{$0.id==id}) {
                    groupSection(g.name,choice:.named(id),tasks:filtered,group:g)
                } else if filtered.isEmpty {
                    VStack(spacing:12) {
                        Image(systemName:query.isEmpty ? "checkmark.circle":"magnifyingglass").font(.system(size:27,weight:.light))
                        Text(query.isEmpty ? "还没有待办" : "没有找到匹配的待办").font(.system(size:12))
                    }.foregroundColor(store.muted).frame(maxWidth:.infinity).padding(.vertical,26)
                } else {
                    VStack(spacing:0){orderedRows(filtered)}
                }
            }.padding(.horizontal,12).padding(.vertical,4)
        }
    }
    @ViewBuilder func groupActions(_ group:TaskGroup) -> some View {
        Button("重命名…"){groupEditor=GroupEditorRequest(group:group)}
        Button("删除分组…",role:.destructive){pendingGroupDeletion=group}
    }
    @ViewBuilder func orderedRows(_ tasks:[Todo])->some View {
        let pending=tasks.filter{!$0.done}
        let done=tasks.filter{$0.done}
        rows(pending)
        if !done.isEmpty && !pending.isEmpty {
            Text("已完成").font(.system(size:10,weight:.medium)).foregroundColor(store.muted)
                .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,3).padding(.top,8).padding(.bottom,4)
        }
        rows(done)
    }
    func groupSection(_ title:String,choice:GroupPick,tasks:[Todo],group:TaskGroup?) -> some View {
        let active=store.dragGroup==choice
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:5){
                Text(title).font(.system(size:11,weight:.semibold)).foregroundColor(active ? store.accent : store.muted)
                Spacer(minLength:2)
                if let group {
                    Menu {groupActions(group)} label:{
                        Image(systemName:"ellipsis").font(.system(size:12,weight:.semibold)).frame(width:21,height:18)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                     .foregroundColor(store.muted).accessibilityLabel("管理分组：\(group.name)").help("重命名或删除分组")
                }
            }.padding(.horizontal,3).padding(.top,5).padding(.bottom,1)
            if tasks.isEmpty {
                Text(query.isEmpty && tab==0 ? "暂无任务，可以拖到这里" : "没有符合当前筛选的任务")
                    .font(.system(size:11)).foregroundColor(store.muted).frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.horizontal,11).padding(.vertical,9)
            } else {
                orderedRows(tasks)
            }
        }.padding(.bottom,4)
         .background(RoundedRectangle(cornerRadius:7).fill(active ? store.accent.opacity(0.18) : tasks.isEmpty ? store.ink.opacity(0.035) : Color.clear))
         .background(GroupDropTarget(choice:choice,store:store))
    }
    func importList(_ text:String)->Bool {
        guard let lines=TaskListPaste.parse(text) else {return false}
        batchDraft=BatchDraft(lines:lines,group:groupPick.groupID)
        return true
    }
    func undoLastBatch(){
        guard !lastBatch.isEmpty else{return}
        store.undoBatch(lastBatch)
        lastBatch=[]
    }
    func addCurrent() {
        let value=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty else {return}
        store.add(value,group:groupPick.groupID); input=""
        if tab==2 {tab=1}
        if !query.isEmpty && !value.localizedCaseInsensitiveContains(query) {query=""}
        adding=true
    }
    var composerPlaceholder:String {
        let name=groupPick.groupID.flatMap {id in store.groups.first(where:{$0.id==id})?.name}
        return name.map{"添加到\($0)…"} ?? "添加一条待办…"
    }
    @ViewBuilder var composer: some View {
        let canAdd = !input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        VStack(spacing:8) {
            if !lastBatch.isEmpty {
                HStack {
                    Text("已添加 \(lastBatch.count) 条").foregroundColor(store.muted)
                    Spacer()
                    Button("撤销整批",action:undoLastBatch).buttonStyle(.plain).foregroundColor(store.accent)
                    Button{lastBatch=[]} label:{Image(systemName:"xmark")}.buttonStyle(.plain).foregroundColor(store.muted).accessibilityLabel("关闭导入提示")
                }.font(.system(size:11))
            }
            HStack(spacing:9) {
                Button {showColors.toggle()} label:{
                    HStack(spacing:4) {
                        Circle().fill(store.colors[store.color]).frame(width:10,height:10)
                        Image(systemName:"chevron.down").font(.system(size:7,weight:.semibold)).foregroundColor(store.muted)
                    }.frame(width:23,height:25).contentShape(Rectangle())
                }.buttonStyle(.plain).help("新任务颜色").accessibilityLabel("新任务颜色")
                 .popover(isPresented:$showColors,arrowEdge:.top){
                    HStack(spacing:7) {
                        ForEach(0..<palette.count,id:\.self){i in
                            Button {store.color=i;store.save();showColors=false} label:{
                                Circle().fill(store.colors[i]).frame(width:12,height:12).padding(4)
                                    .overlay(Circle().strokeBorder(store.color==i ? store.colors[i]:Color.clear))
                            }.buttonStyle(.plain)
                             .accessibilityLabel(["灰","蓝","紫","粉","橙","绿"][i])
                             .accessibilityAddTraits(store.color==i ? .isSelected:[])
                        }
                    }.padding(10).preferredColorScheme(store.light ? .light:.dark)
                 }
                TextField("",text:$input,prompt:Text(composerPlaceholder).foregroundColor(store.light ? Color(white:0.32) : Color(white:0.77)))
                    .textFieldStyle(.plain).font(.system(size:store.fontSize)).foregroundStyle(store.ink).tint(store.accent)
                    .accessibilityLabel(composerPlaceholder)
                    .focused($adding).onSubmit(addCurrent)
                    .background(PasteCapture(enabled:adding,receive:importList))
                Button(action:addCurrent) {
                    Image(systemName:"return").font(.system(size:12,weight:.medium))
                        .frame(width:29,height:25).background(RoundedRectangle(cornerRadius:5).fill(store.accent.opacity(canAdd ? 0.20 : 0.07)))
                }.buttonStyle(.plain).modifier(QuietGlass(enabled:store.glass && canAdd)).disabled(!canAdd).foregroundColor(canAdd ? store.accent : store.muted)
                 .help("添加待办（回车）").accessibilityLabel("添加待办")
            }.padding(.horizontal,10).frame(height:37)
             .background(RoundedRectangle(cornerRadius:8).fill(store.ink.opacity(0.055)))
             .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(store.accent.opacity(adding ? 0.65 : 0.18)))

        }.padding(.horizontal,16).padding(.top,9).padding(.bottom,11)
    }
    var body: some View {
        VStack(spacing:0) {
            header
            if stats {
                CompletionPane(store:store)
            } else if settings {
                QuietSettings(store:store,pinChanged:pinChanged)
            } else {
                if showSearch { search }
                tabs
                groupBar
                Rectangle().fill(store.ink.opacity(0.08)).frame(height:1).padding(.horizontal,16)
                taskList
                if let e=store.error {Text(e).font(.system(size:11)).foregroundColor(.red).padding(10)}
                composer
            }
        }.foregroundColor(store.ink).background {
            ZStack {
                RoundedRectangle(cornerRadius:14).fill((store.light ? Color(white:0.997) : Color(red:0.055,green:0.06,blue:0.07)).opacity(reduceTransparency ? 1 : store.opacity))
                if store.glass && !reduceTransparency {
                    RoundedRectangle(cornerRadius:14).fill(.linearGradient(colors:[store.accent.opacity(store.light ? 0.09:0.10),.clear],startPoint:.topLeading,endPoint:.center)).allowsHitTesting(false)
                    RoundedRectangle(cornerRadius:14).strokeBorder(.linearGradient(colors:[store.ink.opacity(store.light ? 0.16:0.27),store.ink.opacity(0.04),store.ink.opacity(0.12)],startPoint:.topLeading,endPoint:.bottomTrailing)).allowsHitTesting(false)
                }
            }.clipShape(RoundedRectangle(cornerRadius:14))
        }.preferredColorScheme(store.light ? .light : .dark)
        .sheet(item:$editing){task in Editor(task:task,store:store)}
        .sheet(item:$batchDraft){draft in
            BatchReview(draft:draft,groupName:draft.group.flatMap { id in store.groups.first(where:{$0.id==id})?.name },store:store,confirm:{
                lastBatch=store.addBatch(draft.lines,group:draft.group)
                if tab==2 {tab=1}
                query=""
            })
        }
        .sheet(item:$groupEditor){request in
            GroupEditor(request:request,store:store,changed:{ id in
                if request.group == nil {groupPick = .all;tab=0}
            })
        }
        .alert("删除分组？",isPresented:Binding(get:{pendingGroupDeletion != nil},set:{if !$0 {pendingGroupDeletion=nil}}),presenting:pendingGroupDeletion){ group in
            Button("删除分组",role:.destructive){
                store.removeGroup(group.id)
                if groupPick.groupID==group.id {groupPick = .all}
                pendingGroupDeletion=nil
            }
            Button("取消",role:.cancel){pendingGroupDeletion=nil}
        } message:{ group in
            Text("「\(group.name)」里的任务将移到「未分组」，不会删除任务。")
        }
    }
}
struct StatsGlyph: Shape {
    func path(in rect:CGRect)->Path {
        var p=Path()
        let x=rect.minX;let y=rect.minY;let w=rect.width;let h=rect.height
        p.move(to:CGPoint(x:x+w*0.12,y:y+h*0.10))
        p.addLine(to:CGPoint(x:x+w*0.12,y:y+h*0.88))
        p.addLine(to:CGPoint(x:x+w*0.94,y:y+h*0.88))
        for (part,top) in [(0.34,0.51),(0.57,0.30),(0.80,0.42)] {
            p.move(to:CGPoint(x:x+w*part,y:y+h*0.69))
            p.addLine(to:CGPoint(x:x+w*part,y:y+h*top))
        }
        return p
    }
}
struct QuietSettings:View {
    @ObservedObject var store:Store
    let pinChanged:()->Void
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13) {
                VStack(alignment:.leading,spacing:4) {
                    Text("设置").font(.system(size:17,weight:.semibold)).foregroundColor(store.ink)
                    Text("把待办调成你习惯的样子").font(.system(size:11)).foregroundColor(store.muted)
                }
                VStack(alignment:.leading,spacing:0){
                    section("外观",icon:"paintbrush")
                    row("主题"){
                        Picker("主题",selection:$store.light){Text("深色").tag(false);Text("浅色").tag(true)}
                            .labelsHidden().pickerStyle(.segmented).frame(width:112).onChange(of:store.light){_ in store.save()}
                    }
                    line
                    row("字号"){
                        Picker("字号",selection:$store.fontSize){Text("小").tag(12.0);Text("标准").tag(14.0);Text("大").tag(16.0)}
                            .labelsHidden().pickerStyle(.segmented).frame(width:135).onChange(of:store.fontSize){_ in store.save()}
                    }
                    line
                    strength("背景不透明度",value:$store.opacity,range:0.25...1,step:0.01,display:"\(Int((store.opacity*100).rounded()))%")
                    line
                    strength("背景模糊",value:$store.blurRadius,range:0...30,step:1,display:"\(Int(store.blurRadius))")
                    line
                    row("液态玻璃"){
                        Toggle("液态玻璃",isOn:$store.glass).labelsHidden().toggleStyle(.switch).onChange(of:store.glass){_ in store.save()}
                    }
                }.padding(.horizontal,11).padding(.vertical,6).background(RoundedRectangle(cornerRadius:10).fill(store.ink.opacity(0.05)))
                VStack(alignment:.leading,spacing:0){
                    section("窗口",icon:"macwindow")
                    row("始终置顶"){
                        Toggle("始终置顶",isOn:$store.pinned).labelsHidden().toggleStyle(.switch).onChange(of:store.pinned){_ in store.save();pinChanged()}
                    }
                    line
                    row("悬停时展开"){
                        Toggle("悬停时展开",isOn:$store.hoverExpand).labelsHidden().toggleStyle(.switch).onChange(of:store.hoverExpand){_ in store.save()}
                    }
                }.padding(.horizontal,11).padding(.vertical,6).background(RoundedRectangle(cornerRadius:10).fill(store.ink.opacity(0.05)))
                Label("待办仅保存在本机",systemImage:"lock").font(.system(size:10)).foregroundColor(store.muted)
                if store.blurRadius > 0 && store.blurUnavailable {
                    Text("当前系统无法应用背景模糊，已保留透明度。").font(.system(size:10)).foregroundColor(.orange)
                }
            }.padding(.horizontal,16).padding(.top,9).padding(.bottom,14).controlSize(.small)
        }
    }
    var line: some View {Rectangle().fill(store.ink.opacity(0.08)).frame(height:1)}
    func section(_ title:String,icon:String) -> some View {
        Label(title,systemImage:icon).font(.system(size:11,weight:.semibold)).foregroundColor(store.accent)
            .padding(.vertical,6)
    }
    func row<V:View>(_ name:String,@ViewBuilder content:()->V) -> some View {
        HStack(spacing:8){Text(name).font(.system(size:12)).foregroundColor(store.ink);Spacer(minLength:4);content()}
          .frame(minHeight:30)
    }
    func strength(_ name:String,value:Binding<Double>,range:ClosedRange<Double>,step:Double,display:String)->some View {
        row(name) {
            Slider(value:value,in:range,step:step,label:{Text(name)}).labelsHidden()
              .frame(width:93).tint(store.accent).onChange(of:value.wrappedValue){_ in store.save()}
            Text(display).font(.system(size:11,weight:.medium)).monospacedDigit().foregroundColor(store.muted).frame(width:31,alignment:.trailing)
        }
    }
}
enum TaskListPaste {
    static func parse(_ text:String) -> [String]? {
        if text.utf8.count > 1_000_000 {return text.rangeOfCharacter(from:.newlines) == nil ? nil : ["",""]}
        let lines=text.components(separatedBy:.newlines).compactMap{ line -> String? in
            let clean=line.trimmingCharacters(in:.whitespacesAndNewlines)
            let stripped=clean.replacingOccurrences(of:#"^(?:(?:[-*+•‣▪–—]|[0-9０-９]{1,4}[.、)）．]|[一二三四五六七八九十]+、|[（(][0-9０-９]{1,4}[)）])[\t ]*|\[[xX ]\][\t ]*)+"#,with:"",options:.regularExpression)
                .trimmingCharacters(in:.whitespacesAndNewlines)
            return stripped.isEmpty ? nil : stripped
        }
        return lines.count>1 ? lines:nil
    }
}
struct BatchDraft:Identifiable {var id=UUID();var lines:[String];var group:UUID?}
struct BatchReview:View {
    let draft:BatchDraft
    let groupName:String?
    @ObservedObject var store:Store
    let confirm:()->Void
    @Environment(\.dismiss) var dismiss
    var valid:Bool {(2...100).contains(draft.lines.count) && draft.lines.allSatisfy{!$0.isEmpty && $0.count<=2000}}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("从剪贴板添加待办").font(.headline)
            if valid {
                Text("\(draft.lines.count) 条 · \(groupName ?? "未分组")").foregroundColor(store.muted).font(.caption)
                ScrollView {
                    VStack(alignment:.leading,spacing:7) {
                        ForEach(Array(draft.lines.enumerated()),id:\.offset){i,line in
                            HStack(alignment:.top,spacing:8) {
                                Text("\(i+1).").foregroundColor(store.muted).frame(width:27,alignment:.trailing).monospacedDigit()
                                Text(line).frame(maxWidth:.infinity,alignment:.leading).lineLimit(3)
                            }.font(.system(size:12))
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxHeight:150)
            } else {
                Text("一次最多导入 100 条，每条最多 2000 字。请把清单分成较小的几段再粘贴。").font(.system(size:12)).foregroundColor(store.muted)
            }
            HStack {Spacer();Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button(valid ? "添加 \(draft.lines.count) 条":"添加"){confirm();dismiss()}
                    .keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }.padding(18).frame(width:320).preferredColorScheme(store.light ? .light:.dark)
    }
}
struct PasteCapture:NSViewRepresentable {
    let enabled:Bool
    let receive:(String)->Bool
    final class Capture:NSView {
        var enabled=false
        var receive:((String)->Bool)?
        var monitor:Any?
        override func hitTest(_ point:NSPoint)->NSView? {nil}
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor {NSEvent.removeMonitor(monitor);self.monitor=nil}
            guard window != nil else{return}
            monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] event in
                guard let self else {return event}
                return self.intercept(event) ? nil:event
            }
        }
        func intercept(_ event:NSEvent,pasteboard:NSPasteboard = .general)->Bool {
            guard enabled,let myWindow=window,event.window===myWindow,
                  event.modifierFlags.intersection([.command,.shift,.option,.control]) == .command,
                  event.charactersIgnoringModifiers?.lowercased()=="v",
                  let text=pasteboard.string(forType:.string) else{return false}
            return receive?(text) ?? false
        }
        deinit {if let monitor {NSEvent.removeMonitor(monitor)}}
    }
    func makeNSView(context:Context)->Capture {Capture()}
    func updateNSView(_ v:Capture,context:Context){v.enabled=enabled;v.receive=receive}
}
struct GroupDropTarget:NSViewRepresentable {
    let choice:GroupPick
    let store:Store
    final class Target:NSView {
        static let targets=NSHashTable<Target>.weakObjects()
        var choice=GroupPick.all
        weak var store:Store?
        override init(frame:NSRect){super.init(frame:frame);Self.targets.add(self)}
        required init?(coder:NSCoder){fatalError()}
        override func hitTest(_ point:NSPoint)->NSView? {nil}
        static func target(at point:NSPoint,window:NSWindow?,store:Store,source:Todo)->Target? {
            guard let window else{return nil}
            return targets.allObjects.first{target in
                target.window===window && target.store===store && target.choice != .all && target.choice.groupID != source.group
                && !target.visibleRect.isEmpty && target.convert(target.visibleRect.intersection(target.bounds),to:nil).contains(point)
                && window.contentView.map{$0.bounds.contains($0.convert(point,from:nil))} == true
            }
        }
    }
    func makeNSView(context:Context)->Target {Target()}
    func updateNSView(_ v:Target,context:Context){v.choice=choice;v.store=store}
}
struct QuietGlass: ViewModifier {
    var enabled:Bool
    @Environment(\.accessibilityReduceTransparency) var reduced
    @ViewBuilder func body(content:SwiftUI._ViewModifier_Content<Self>) -> some View {
        if enabled && !reduced {
            if #available(macOS 26.0,*) {
                content.glassEffect(.regular.interactive(),in:Capsule())
            } else {
                content.background(.regularMaterial,in:Capsule())
            }
        } else {content}
    }
}
struct GroupEditorRequest: Identifiable { var id=UUID(); var group:TaskGroup? }
struct GroupEditor: View {
    let request: GroupEditorRequest
    @ObservedObject var store: Store
    let changed:(UUID?) -> Void
    @Environment(\.dismiss) var dismiss
    @State var name=""
    @State var invalid=false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(request.group == nil ? "新建分组" : "管理分组").font(.headline)
            TextField("组名",text:$name).textFieldStyle(.roundedBorder)
            if invalid {Text("请输入 1–32 个字符，组名不能重复。").font(.caption).foregroundColor(.orange)}
            HStack {
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    if let id=store.putGroup(name,editing:request.group?.id){changed(id);dismiss()}
                    else {invalid=true}
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:315).onAppear{name=request.group?.name ?? ""}

    }
}
struct CompletionPane: View {
    @ObservedObject var store:Store
    @State var day:Date?
    enum Period {case today,week,month}
    @State var period=Period.week
    var body:some View {
        TimelineView(.periodic(from:.now,by:60)){context in
            let report=CompletionReport(store.tasks,now:context.date)
            let overall = period == .today ? report.today : period == .month ? report.month : report.week
            let entries=day.map{report.tasks(on:$0)} ?? overall
            ScrollView {
                VStack(alignment:.leading,spacing:12){
                    Text("完成统计").font(.system(size:16,weight:.semibold)).foregroundStyle(store.ink)
                    HStack(spacing:8) {
                        card("今天",report.today.count,selected:period == .today && day==nil){day=nil;period = .today}
                        card("本周",report.week.count,selected:period == .week && day==nil){day=nil;period = .week}
                        card("本月",report.month.count,selected:period == .month){day=nil;period = .month}
                    }
                    if period != .month {
                    HStack(spacing:5) {
                        let top=max(1,report.days.map{report.tasks(on:$0).count}.max() ?? 1)
                        ForEach(Array(report.days.enumerated()),id:\.element){i,date in
                            let count=report.tasks(on:date).count
                            Button {day = day==date ? nil:date;period = .week} label:{
                                VStack(spacing:4) {
                                    Text("\(count)").font(.system(size:10,weight:.medium)).monospacedDigit()
                                    VStack{Spacer(minLength:0);RoundedRectangle(cornerRadius:3).fill(store.accent.opacity(count==0 ? 0.16 : 0.7)).frame(width:13,height:max(3,26*CGFloat(count)/CGFloat(top)))}
                                        .frame(height:26)
                                    Text(["一","二","三","四","五","六","日"][i]).font(.system(size:10))
                                }.padding(.vertical,5).frame(maxWidth:.infinity)
                                    .background(RoundedRectangle(cornerRadius:6).fill(day==date ? store.accent.opacity(0.15) : .clear))
                            }.buttonStyle(.plain).foregroundColor(day==date ? store.accent:store.muted)
                             .accessibilityLabel("周\(["一","二","三","四","五","六","日"][i])完成 \(count) 项")
                             .disabled(date > context.date)
                        }
                    }
                    }
                    Text(day.map{"\($0.formatted(.dateTime.month().day())) · 完成明细"} ?? (period == .today ? "今天 · 完成明细" : period == .month ? "本月 · 完成明细" : "本周 · 完成明细")).font(.system(size:11,weight:.medium)).foregroundColor(store.muted)
                    if entries.isEmpty {Text("这段时间还没有完成记录").font(.system(size:12)).foregroundColor(store.muted)}
                    ForEach(entries){t in
                        HStack(spacing:8) {
                            Image(systemName:"checkmark.circle.fill").font(.system(size:12)).foregroundColor(store.accent)
                            Text(t.text).font(.system(size:store.fontSize-1)).foregroundColor(store.colors[min(5,max(0,t.color))]).frame(maxWidth:.infinity,alignment:.leading)
                            if let date=t.completedAt {Text(date.formatted(.dateTime.month().day())).font(.system(size:10)).foregroundColor(store.muted)}
                        }.padding(.vertical,3)
                    }
                    if store.tasks.contains(where:{$0.done && $0.completedAt==nil}) {
                        Text("旧版没有记录完成日期的待办不计入统计。").font(.system(size:10)).foregroundColor(store.muted)
                    }
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
    func card(_ title:String,_ count:Int,selected:Bool,action:@escaping ()->Void)->some View {
        Button(action:action) {
            VStack(alignment:.leading,spacing:3) {
                Text(title).font(.system(size:11)).foregroundColor(store.muted)
                Text("\(count)").font(.system(size:23,weight:.semibold)).monospacedDigit().foregroundColor(store.accent)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12).padding(.vertical,8)
             .background(RoundedRectangle(cornerRadius:9).fill(selected ? store.accent.opacity(0.14):store.ink.opacity(0.056)))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }
}
struct ReorderHandle: NSViewRepresentable {
    let task: Todo
    let store: Store
    final class Handle: NSView {
        static let handles=NSHashTable<Handle>.weakObjects()
        static var active: Handle?
        static weak var destination: Handle?
        var taskID=UUID()
        weak var store: Store?
        var preview: NSPanel?
        var grabOffset=NSPoint.zero
        var downPoint=NSPoint.zero
        func beginPreview(_ event: NSEvent) {
            guard preview==nil,let window=window,let content=window.contentView,let store=store,
                  let task=store.tasks.first(where:{$0.id==taskID}) else{return}
            let width=window.frame.width-24
            let textWidth=max(100,width-89)
            let textHeight=(task.text as NSString).boundingRect(with:NSSize(width:textWidth,height:10000),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:NSFont.systemFont(ofSize:store.fontSize)]).height
            let height=max(32,ceil(textHeight)+12)
            let handleRect=convert(bounds,to:nil)
            let rowRect=NSRect(x:12,y:handleRect.maxY+6-height,width:width,height:height)
            let local=content.convert(rowRect,from:nil)
            guard let bitmap=content.bitmapImageRepForCachingDisplay(in:local) else{return}
            content.cacheDisplay(in:local,to:bitmap)
            let image=NSImage(size:rowRect.size);image.addRepresentation(bitmap)
            let frame=window.convertToScreen(rowRect)
            let panel=NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=true;panel.ignoresMouseEvents=true
            let view=NSImageView(frame:NSRect(origin:.zero,size:frame.size));view.image=image;view.imageScaling = .scaleAxesIndependently
            view.wantsLayer=true;view.layer?.backgroundColor=(store.light ? NSColor(white:0.98,alpha:0.97):NSColor(white:0.10,alpha:0.97)).cgColor
            view.layer?.cornerRadius=7;view.layer?.masksToBounds=true;view.layer?.borderWidth=1;view.layer?.borderColor=NSColor.systemBlue.withAlphaComponent(0.5).cgColor
            panel.contentView=view;window.addChildWindow(panel,ordered:.above);panel.orderFront(nil)
            let down=window.convertPoint(toScreen:downPoint);grabOffset=NSPoint(x:down.x-frame.minX,y:down.y-frame.minY)
            preview=panel;withAnimation(.easeOut(duration:0.1)){store.draggingID=taskID}
        }
        override var mouseDownCanMoveWindow: Bool {false}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {true}
        override init(frame: NSRect){super.init(frame:frame);Self.handles.add(self)}
        required init?(coder: NSCoder){fatalError()}
        override func resetCursorRects(){addCursorRect(bounds,cursor:.openHand)}
        override func draw(_ dirtyRect: NSRect){
            let selected=Self.active===self || Self.destination===self
            (selected ? NSColor.systemBlue:NSColor.secondaryLabelColor.withAlphaComponent(0.55)).setStroke()
            let path=NSBezierPath();path.lineWidth=selected ? 2:1
            for y in [7.0,10.0,13.0] {path.move(to:NSPoint(x:2,y:y));path.line(to:NSPoint(x:bounds.maxX-1,y:y))};path.stroke()
        }
        override func mouseDown(with event: NSEvent){store?.dragGroup=nil;Self.active=self;Self.destination=nil;downPoint=event.locationInWindow;needsDisplay=true;NSCursor.closedHand.push()}
        override func mouseDragged(with event: NSEvent){
            guard Self.active===self,let store=store,let source=store.tasks.first(where:{$0.id==taskID}) else{return}
            if !CommandLine.arguments.contains("--ui-self-test") {beginPreview(event)}
            if let point=window?.convertPoint(toScreen:event.locationInWindow) {preview?.setFrameOrigin(NSPoint(x:point.x-grabOffset.x,y:point.y-grabOffset.y))}
            let group=GroupDropTarget.Target.target(at:event.locationInWindow,window:window,store:store,source:source)?.choice
            if store.dragGroup != group {store.dragGroup=group}
            if group != nil {Self.destination?.needsDisplay=true;Self.destination=nil;return}
            let candidates=Self.handles.allObjects.filter {handle in
                handle.window===self.window && !handle.visibleRect.isEmpty && handle.taskID != self.taskID && store.tasks.contains(where:{$0.id==handle.taskID && $0.done==source.done && $0.group==source.group})
            }
            let target=candidates.min {abs($0.convert($0.bounds,to:nil).midY-event.locationInWindow.y)<abs($1.convert($1.bounds,to:nil).midY-event.locationInWindow.y)}
            Self.destination?.needsDisplay=true
            if let target=target,abs(target.convert(target.bounds,to:nil).midY-event.locationInWindow.y)<18 {Self.destination=target} else {Self.destination=nil}
            Self.destination?.needsDisplay=true
        }
        override func mouseUp(with event: NSEvent){
            guard Self.active===self else{return}
            if let store=store,let source=store.tasks.first(where:{$0.id==taskID}),
               let target=GroupDropTarget.Target.target(at:event.locationInWindow,window:window,store:store,source:source),
               store.dragGroup==target.choice {
                withAnimation(.easeInOut(duration:0.16)){store.setGroup(taskID,target.choice.groupID)}
            } else if let target=Self.destination,store?.dragGroup==nil,let store=store,let from=store.tasks.firstIndex(where:{$0.id==taskID}),let to=store.tasks.firstIndex(where:{$0.id==target.taskID}) {
                withAnimation(.easeInOut(duration:0.16)){store.move(taskID,to:target.taskID,after:from<to)}
            }
            if let preview=preview {window?.removeChildWindow(preview);preview.orderOut(nil);self.preview=nil}
            withAnimation(.easeOut(duration:0.12)){store?.draggingID=nil;store?.dragGroup=nil}
            Self.destination?.needsDisplay=true;Self.destination=nil;Self.active=nil;needsDisplay=true;NSCursor.pop()
        }
    }
    func makeNSView(context: Context) -> Handle {let view=Handle();view.taskID=task.id;view.store=store;return view}
    func updateNSView(_ view: Handle,context: Context){view.taskID=task.id;view.store=store}
}
struct Editor: View {
    let task: Todo
    @ObservedObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var text=""
    @State var color=0
    @State var group:UUID?
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            Text("编辑待办").font(.headline)
            TextEditor(text:$text).font(.system(size:store.fontSize)).frame(height:100)
            HStack(spacing:14){ForEach(0..<palette.count,id:\.self){i in Button {color=i} label:{Circle().fill(store.colors[i]).frame(width:18,height:18).padding(4).overlay(Circle().stroke(color==i ? store.ink:.clear,lineWidth:1))}.buttonStyle(.plain)}}
            if !store.groups.isEmpty {
                Picker("分组",selection:$group) {
                    Text("未分组").tag(nil as UUID?)
                    ForEach(store.groups){g in Text(g.name).tag(g.id as UUID?)}
                }
            }
            HStack {Spacer();Button("取消"){dismiss()}.keyboardShortcut(.cancelAction);Button("保存"){store.update(task.id,text:text.trimmingCharacters(in:.whitespacesAndNewlines),color:color);store.setGroup(task.id,group);dismiss()}.keyboardShortcut(.defaultAction).disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}
        }.padding(24).frame(width:330).preferredColorScheme(store.light ? .light : .dark).onAppear{text=task.text;color=task.color;group=task.group}
    }
}
// Keep the blur in a separate masked layer: masking the NSView backing layer
// prevents WindowServer backdrop sampling; whole-window blur leaks at corners.
class BlurContainer: NSVisualEffectView {
    private let clipLayer=CALayer()
    private var backdrop: CALayer?
    private var blurFilter: NSObject?
    private let host: NSHostingView<Content>
    var expandedHeight: CGFloat = 460 {didSet {needsLayout=true}}
    var hoverChanged: ((Bool)->Void)?
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        if let area=hoverArea {removeTrackingArea(area)}
        let area=NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect,.enabledDuringMouseDrag],owner:self,userInfo:nil)
        addTrackingArea(area);hoverArea=area
    }
    override func mouseEntered(with event: NSEvent){hoverChanged?(true)}
    override func mouseExited(with event: NSEvent){hoverChanged?(false)}
    init(content: Content) {
        host=NSHostingView(rootView:content)
        super.init(frame:.zero)
        state = .active
        blendingMode = .behindWindow
        setValue(true,forKey:"clear")
        wantsLayer=true
        layerUsesCoreImageFilters=false
        layer?.masksToBounds=false
        clipLayer.cornerRadius=14
        clipLayer.masksToBounds=true
        clipLayer.setValue(true,forKey:"allowsGroupBlending")
        layer?.addSublayer(clipLayer)
        if let type=NSClassFromString("CABackdropLayer") as? CALayer.Type,
           let filterClass=NSClassFromString("CAFilter") as? NSObject.Type,
           let filter=filterClass.perform(NSSelectorFromString("filterWithType:"),with:"gaussianBlur")?.takeUnretainedValue() as? NSObject {
            let b=type.init()
            b.setValue(true,forKey:"windowServerAware")
            b.setValue(true,forKey:"enabled")
            b.setValue(UUID().uuidString,forKey:"groupName")
            b.setValue(true,forKey:"ignoresOffscreenGroups")
            b.setValue(true,forKey:"allowsGroupBlending")
            b.allowsGroupOpacity=true
            b.setValue(false,forKey:"allowsInPlaceFiltering")
            b.setValue(1.0,forKey:"scale")
            b.setValue(0.0,forKey:"bleedAmount")
            b.cornerRadius=14
            b.masksToBounds=true
            filter.setValue(0.0,forKey:"inputRadius")
            filter.setValue(true,forKey:"inputNormalizeEdges")
            b.filters=[filter]
            clipLayer.addSublayer(b)
            backdrop=b;blurFilter=filter
        }
        host.autoresizingMask=[.width,.height]
        addSubview(host)
    }
    required init?(coder: NSCoder) {fatalError("init(coder:) has not been implemented")}
    override var isOpaque: Bool {false}
    override func layout() {
        super.layout()
        CATransaction.begin();CATransaction.setDisableActions(true)
        clipLayer.frame=bounds
        backdrop?.frame=bounds
        let height=max(bounds.height,expandedHeight)
        host.frame=NSRect(x:0,y:bounds.height-height,width:bounds.width,height:height)
        CATransaction.commit()
    }
    func setBlur(_ radius: Double) -> Bool {
        guard let backdrop=backdrop,let filter=blurFilter else {return false}
        CATransaction.begin();CATransaction.setDisableActions(true)
        filter.setValue(radius,forKey:"inputRadius")
        backdrop.filters=[filter]
        backdrop.setValue(radius,forKeyPath:"filters.gaussianBlur.inputRadius")
        backdrop.isHidden=radius==0
        CATransaction.commit()
        return true
    }
}

class TodoWindow: NSWindow {
    override var canBecomeKey: Bool {true}
    override var canBecomeMain: Bool {true}
}
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store=Store()
    var window: NSWindow!
    var status: NSStatusItem!
    var subscriptions=Set<AnyCancellable>()
    var hoverTimer: Timer?
    var collapsed=false
    var fullHeight: CGFloat=460
    var changingFrame=false
    var animating=false
    var pointerInside=false
    func setCollapsed(_ value: Bool,animated: Bool=true) {
        guard collapsed != value,window.attachedSheet == nil else{return}
        guard !animating else{return}
        changingFrame=true
        if value {fullHeight=window.frame.height}
        collapsed=value
        var frame=window.frame
        let height=value ? CGFloat(40):fullHeight
        frame.origin.y=frame.maxY-height;frame.size.height=height
        window.minSize=NSSize(width:340,height:40)
        (window.contentView as? BlurContainer)?.expandedHeight=fullHeight
        if animated {
            animating=true
            NSAnimationContext.runAnimationGroup({context in
                context.duration=0.18
                context.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
                window.animator().setFrame(frame,display:true)
            },completionHandler:{[weak self] in
                guard let self=self else{return}
                self.animating=false;self.changingFrame=false
                self.window.minSize=NSSize(width:340,height:self.collapsed ? 40:280)
                self.pollHover()
            })
        } else {window.setFrame(frame,display:true);changingFrame=false;window.minSize=NSSize(width:340,height:value ? 40:280)}
    }
    func hoverChanged(_ inside: Bool) {
        pointerInside=inside
        guard store.hoverExpand,window.isVisible,window.attachedSheet == nil,NSEvent.pressedMouseButtons==0,ReorderHandle.Handle.active==nil else{return}
        setCollapsed(!inside)
    }
    func pollHover() {
        guard window.isVisible,!animating else{return}
        if !store.hoverExpand {setCollapsed(false);return}
        guard window.attachedSheet == nil,NSEvent.pressedMouseButtons==0,ReorderHandle.Handle.active==nil else{return}
        let inside=window.frame.contains(NSEvent.mouseLocation)
        setCollapsed(!inside)
    }
    func saveFullFrame() {
        guard !changingFrame,!collapsed else{return}
        fullHeight=window.frame.height
        (window.contentView as? BlurContainer)?.expandedHeight=fullHeight
        UserDefaults.standard.set(NSStringFromRect(window.frame),forKey:"QuietTodoFullFrameV2")
    }
    func windowDidResize(_ notification: Notification){saveFullFrame()}
    func windowDidMove(_ notification: Notification){
        guard !changingFrame else{return}
        var frame=window.frame
        if collapsed {frame.origin.y=frame.maxY-fullHeight;frame.size.height=fullHeight}
        UserDefaults.standard.set(NSStringFromRect(frame),forKey:"QuietTodoFullFrameV2")
    }
    func updateBlur() {
        let success=(window.contentView as? BlurContainer)?.setBlur(store.blurRadius) ?? false
        if store.blurUnavailable == success {store.blurUnavailable = !success}
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installMainMenu()
        window=TodoWindow(contentRect:NSRect(x:0,y:0,width:390,height:460),styleMask:[.borderless,.resizable],backing:.buffered,defer:false)
        window.title="待办"
        window.titleVisibility = .hidden; window.titlebarAppearsTransparent=true
        window.standardWindowButton(.closeButton)?.isHidden=true;window.standardWindowButton(.miniaturizeButton)?.isHidden=true;window.standardWindowButton(.zoomButton)?.isHidden=true
        window.isOpaque=false;window.backgroundColor = NSColor.white.withAlphaComponent(0.001);window.hasShadow=true
        window.isMovableByWindowBackground=false;window.minSize=NSSize(width:340,height:280)
        window.isReleasedWhenClosed=false;window.delegate=self
        window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        if let saved=UserDefaults.standard.string(forKey:"QuietTodoFullFrameV2") {
            let frame=NSRectFromString(saved)
            if frame.width>=340 && frame.height>=280 && NSScreen.screens.contains(where:{$0.visibleFrame.intersects(frame)}) {window.setFrame(frame,display:false)} else {window.center()}
        } else {window.center()}
        fullHeight=window.frame.height
        window.contentView=BlurContainer(content:Content(store:store,pinChanged:{[weak self] in self?.updatePin()},hide:{[weak self] in self?.window.orderOut(nil)}))
        if window.responds(to:NSSelectorFromString("setShouldAutoFlattenLayerTree:")) {window.setValue(false,forKey:"shouldAutoFlattenLayerTree")}
        if window.responds(to:NSSelectorFromString("setCanHostLayersInWindowServer:")) {
            window.setValue(false,forKey:"canHostLayersInWindowServer")
            window.setValue(true,forKey:"canHostLayersInWindowServer")
        }
        (window.contentView as? BlurContainer)?.expandedHeight=fullHeight
        (window.contentView as? BlurContainer)?.hoverChanged={[weak self] inside in self?.hoverChanged(inside)}
        pointerInside=window.frame.contains(NSEvent.mouseLocation)
        updatePin()
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image=QuietMark.template ?? NSImage(systemSymbolName:"checklist",accessibilityDescription:"待办")
        status.button?.setAccessibilityLabel("待办")
        let menu=NSMenu();menu.addItem(withTitle:"打开待办",action:#selector(show),keyEquivalent:"");menu.addItem(withTitle:"隐藏窗口",action:#selector(hideWindow),keyEquivalent:"");menu.addItem(.separator());menu.addItem(withTitle:"退出待办",action:#selector(quit),keyEquivalent:"q")
        for item in menu.items {item.target=self};status.menu=menu
        show()
        hoverTimer=Timer.scheduledTimer(withTimeInterval:0.04,repeats:true){[weak self] _ in self?.pollHover()}
        store.$hoverExpand.dropFirst().sink {[weak self] enabled in
            DispatchQueue.main.async {guard let self=self else{return};if !enabled {self.setCollapsed(false)} else {self.pointerInside=self.window.frame.contains(NSEvent.mouseLocation);self.pollHover()}}
        }.store(in:&subscriptions)
        store.$blurRadius.sink {[weak self] _ in
            DispatchQueue.main.async {self?.updateBlur()}
        }.store(in:&subscriptions)
    }
    func installMainMenu() {
        let main=NSMenu()
        let applicationItem=NSMenuItem(); main.addItem(applicationItem)
        let application=NSMenu(); application.addItem(withTitle:"退出待办",action:#selector(quit),keyEquivalent:"q").target=self; applicationItem.submenu=application
        let editItem=NSMenuItem(); main.addItem(editItem)
        let edit=NSMenu(title:"编辑")
        for (title, action, key) in [("撤销", "undo:", "z"), ("重做", "redo:", "Z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle:title,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        editItem.submenu=edit
        NSApp.mainMenu=main
    }
    func updatePin(){window.level=store.pinned ? .floating:.normal}
    @objc func show(){setCollapsed(false,animated:false);pointerInside=true;window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)}
    @objc func hideWindow(){window.orderOut(nil)}
    @objc func quit(){NSApp.terminate(nil)}
    func windowShouldClose(_ sender:NSWindow)->Bool {sender.orderOut(nil);return false}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
}
if CommandLine.arguments.contains("--self-test") {
    let file=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("quiet-todo-test-\(UUID()).json")
    let legacy = "{\"tasks\":[],\"opacity\":0.92,\"pinned\":true,\"color\":1}"
    try! Data(legacy.utf8).write(to:file)
    let s=Store(file:file)
    assert(s.light && s.blurRadius == 0 && s.error == nil && s.fontSize == 14)
    for size in [12.0,14.0,16.0] { s.fontSize=size; s.save(); assert(Store(file:file).fontSize == size) }
    s.add("  测试任务  "); s.add("   ")
    assert(s.tasks.count==1 && s.tasks[0].text=="测试任务")
    let first=s.tasks[0].id
    s.add("另一条"); let second=s.tasks[0].id
    assert(s.tasks.map{$0.id} == [second,first])
    assert(s.tasks[0].color==2 && s.color==3)
    s.toggle(second); s.toggle(first)
    assert(s.tasks.filter{$0.done}.map{$0.id} == [first,second])
    assert(Store(file:file).tasks.filter{$0.done}.map{$0.id} == [first,second])
    s.toggle(second)
    assert(s.tasks.filter{!$0.done}.first?.id==second)
    s.toggle(first)
    s.move(second,to:first,after:true)
    assert(s.tasks.map{$0.id} == [first,second])
    s.add("最新任务"); let newest=s.tasks[0].id
    assert(s.tasks.map{$0.id} == [newest,first,second])
    s.toggle(first); let before=s.tasks.map{$0.id}
    s.move(newest,to:first,after:true); assert(s.tasks.map{$0.id} == before)
    s.update(first,text:"编辑后的工作",color:3)
    s.light=true; s.blurRadius=9; s.opacity=0.5; s.pinned=false; s.hoverExpand=true; s.save()
    let restored=Store(file:file)
    assert(restored.tasks.map{$0.id} == s.tasks.map{$0.id})
    assert(restored.tasks.first(where:{$0.id==first})?.text=="编辑后的工作")
    assert(restored.light && restored.blurRadius==9 && restored.opacity==0.5 && !restored.pinned && restored.hoverExpand)
    for id in [first,second,newest] {restored.delete(id)}
    assert(Store(file:file).tasks.isEmpty)
    try? FileManager.default.removeItem(at:file)
    let fixture=Store(file:file)
    let g=fixture.putGroup("工作")!; let h=fixture.putGroup("个人")!
    assert(fixture.putGroup(" 工作 ")==nil)
    fixture.add("分组待办",group:g); let id=fixture.tasks[0].id
    assert(Store(file:file).tasks.first?.group==g)
    fixture.setGroup(id,h);assert(fixture.tasks[0].group==h)
    fixture.removeGroup(h);assert(fixture.tasks[0].group==nil)
    assert(fixture.putGroup("项目",editing:g)==g)
    var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(secondsFromGMT:8*3600)!
    let now=c.date(from:DateComponents(year:2026,month:12,day:17,hour:13))!
    let monday=c.date(from:DateComponents(year:2026,month:12,day:14,hour:0))!
    let old=Todo(text:"旧版已完成",color:1,done:true)
    fixture.toggle(id,now:now)
    let report=CompletionReport(fixture.tasks+[old,Todo(text:"周一",color:1,done:true,completedAt:monday),Todo(text:"上周",color:1,done:true,completedAt:monday.addingTimeInterval(-1)),Todo(text:"未来",color:1,done:true,completedAt:now.addingTimeInterval(1))],now:now,calendar:c)
    assert(report.today.count==1 && report.week.count==2 && report.month.count==3 && report.tasks(on:monday).count==1)
    let monthStart=c.date(from:DateComponents(year:2026,month:12,day:1,hour:0))!
    let monthEdge=CompletionReport([Todo(text:"月初",color:1,done:true,completedAt:monthStart),Todo(text:"上月底",color:1,done:true,completedAt:monthStart.addingTimeInterval(-1))],now:now,calendar:c)
    assert(monthEdge.month.map(\.text)==["月初"] && monthEdge.week.isEmpty)
    assert(Store(file:file).tasks.first?.completedAt==now)
    fixture.toggle(id,now:now);assert(CompletionReport(fixture.tasks,now:now,calendar:c).week.isEmpty)
    fixture.glass=false;fixture.save();assert(!Store(file:file).glass)
    try? FileManager.default.removeItem(at:file)
    let existing=fixture.tasks[0].id
    let lines=TaskListPaste.parse("1. 修改标题\r\n• 调整间距\n- [x] 检查移动端\n\n4、复核文案")!
    assert(lines==["修改标题","调整间距","检查移动端","复核文案"])
    assert(TaskListPaste.parse("普通单行")==nil)
    assert(TaskListPaste.parse("2026 年 12 月\n3D 输出") == ["2026 年 12 月","3D 输出"])
    let imported=fixture.addBatch(lines,group:g)
    assert(imported.count==4 && fixture.tasks.prefix(4).map(\.text)==lines && fixture.tasks.prefix(4).allSatisfy{$0.group==g && !$0.done})
    fixture.add("期间新建的待办")
    fixture.undoBatch(imported)
    assert(fixture.tasks.count==2 && fixture.tasks.contains(where:{$0.id==existing}) && fixture.tasks.first?.text=="期间新建的待办")
    assert(Store(file:file).tasks.count==2)
    try? FileManager.default.removeItem(at:file)
    print("PASS: multiline markers, order, grouping, persisted one-batch undo")
    print("PASS: group add/rename/move/remove, completion periods, timezone, rollback, old data migration, glass setting")
    print("PASS: legacy data, font persistence, newest first, recently completed first, reopen order, restore to pending, manual reorder, cross-state protection, edit, settings, delete")
    exit(0)
}
if CommandLine.arguments.contains("--upgrade-self-test") {
    assert(Bundle.main.bundleIdentifier=="local.quiet.todo")
    assert(Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String=="待办")
    assert(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String=="1.8.4")
    assert(Store.defaultDataURL.path.hasSuffix("/Library/Application Support/QuietTodo/tasks.json"))
    let id="7639EF13-1A6B-41AD-969E-514A310FE963"
    let legacy="""
    {"tasks":[{"id":"\(id)","text":"旧待办","color":2,"done":false},{"id":"01EF1A66-3DB5-4C0F-9F63-CF9B8AB8C223","text":"旧完成","color":4,"done":true}],"opacity":0.8,"pinned":false,"color":3,"light":false,"frosted":false,"hoverExpand":true,"fontSize":16.0}
    """
    let file=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("QuietTodoUpgrade-\(UUID()).json")
    defer{try? FileManager.default.removeItem(at:file)}
    try! Data(legacy.utf8).write(to:file)
    let app=Store(file:file)
    assert(app.tasks.count==2 && app.tasks.first?.id.uuidString==id && app.tasks[1].done)
    assert(app.groups.isEmpty && app.tasks[1].completedAt==nil && app.error==nil)
    assert(!app.light && !app.pinned && app.hoverExpand && app.opacity==0.8 && app.fontSize==16)
    let g=app.putGroup("迁移测试")!;app.setGroup(app.tasks[0].id,g)
    let loaded=Store(file:file)
    assert(loaded.tasks.map(\.text)==["旧待办","旧完成"] && loaded.tasks[0].group==g && loaded.tasks[1].done)
    print("PASS: original application identity and data directory, legacy tasks and preferences, saved groups, no demo seeding")
} else if CommandLine.arguments.contains("--ui-self-test") {
    let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
    let file=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("quiettodo-qa-\(UUID()).json")
    defer{try? FileManager.default.removeItem(at:file)}
    let s=Store(file:file)
    let g=s.putGroup("工作")!
    s.add("合成任务")
    let id=s.tasks[0].id
    let win=NSWindow(contentRect:NSRect(x:0,y:0,width:350,height:300),styleMask:[.borderless],backing:.buffered,defer:false)
    let base=NSView(frame:NSRect(x:0,y:0,width:350,height:300))
    win.contentView=base
    let handle=ReorderHandle.Handle(frame:NSRect(x:20,y:80,width:14,height:20));handle.taskID=id;handle.store=s;base.addSubview(handle)
    let target=GroupDropTarget.Target(frame:NSRect(x:45,y:165,width:100,height:70));target.store=s;target.choice = .named(g);base.addSubview(target)
    let capture=PasteCapture.Capture(frame:NSRect(x:10,y:20,width:60,height:20));base.addSubview(capture)
    let board=NSPasteboard.withUniqueName();defer{board.releaseGlobally()}
    board.setString("1.第一条\n2.第二条",forType:.string)
    let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,windowNumber:win.windowNumber,context:nil,characters:"v",charactersIgnoringModifiers:"v",isARepeat:false,keyCode:9)!
    var incoming:[String] = []
    capture.receive={incoming=TaskListPaste.parse($0) ?? [];return !incoming.isEmpty}
    assert(!capture.intercept(key,pasteboard:board))
    capture.enabled=true
    assert(capture.intercept(key,pasteboard:board) && incoming==["第一条","第二条"])
    board.setString("单行",forType:.string); assert(!capture.intercept(key,pasteboard:board))
    func mouse(_ type:NSEvent.EventType,_ point:NSPoint)->NSEvent {
        NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:0,windowNumber:win.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
    }
    let from=NSPoint(x:25,y:86),to=NSPoint(x:110,y:172),outside=NSPoint(x:300,y:240)
    handle.mouseDown(with:mouse(.leftMouseDown,from));handle.mouseDragged(with:mouse(.leftMouseDragged,to));assert(s.dragGroup == .named(g))
    handle.mouseUp(with:mouse(.leftMouseUp,to));assert(s.tasks[0].group==g && s.dragGroup==nil)
    target.choice = .ungrouped
    handle.mouseDown(with:mouse(.leftMouseDown,from));handle.mouseDragged(with:mouse(.leftMouseDragged,to))
    assert(GroupDropTarget.Target.target(at:outside,window:win,store:s,source:s.tasks[0])==nil,"outside geometry rejected")
    let outsideEvent=mouse(.leftMouseUp,outside)
    assert(outsideEvent.locationInWindow==outside,"event coordinate preserved")
    handle.mouseUp(with:outsideEvent)
    assert(s.tasks[0].group==g)
    handle.mouseDown(with:mouse(.leftMouseDown,from));handle.mouseDragged(with:mouse(.leftMouseDragged,to));handle.mouseUp(with:mouse(.leftMouseUp,to))
    assert(s.tasks[0].group==nil && s.tasks[0].id==id)
    print("PASS: native event handlers: drag to group, outside cancels, drag to ungrouped, paste routing")
} else {
let app=NSApplication.shared
let delegate=AppDelegate()
app.delegate=delegate
app.run()
}
