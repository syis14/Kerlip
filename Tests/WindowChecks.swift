import AppKit
import ApplicationServices

/// Synthetic metadata only. Does not query AX, list apps, or request focus.
@main enum WindowChecks {
    static func main() {
        typealias Slot = WindowCycle.Slot
        typealias Standard = WindowCycle.Standard
        let base = CGRect(x:-528,y:75,width:520,height:300)
        func metadata(_ number: UInt32, _ pid: Int32, _ frame: CGRect) -> [String:Any] {
            [kCGWindowNumber as String:NSNumber(value:number),kCGWindowOwnerPID as String:NSNumber(value:pid),
             kCGWindowLayer as String:0,kCGWindowAlpha as String:1,kCGWindowBounds as String:frame.dictionaryRepresentation]
        }
        var checks = 0
        func check(_ ok: Bool, _ note: String) {
            precondition(ok,note)
            checks += 1
        }
        let valid = metadata(1,100,base)
        check(Slot(valid,excluding:100) == nil,"Never include Kerlip")
        for (key,value) in [(kCGWindowLayer,4),(kCGWindowAlpha,0),(kCGWindowNumber,0),(kCGWindowOwnerPID,-1)] {
            var m = valid
            m[key as String] = value
            check(Slot(m,excluding:50) == nil,"Skip invalid window metadata")
        }
        check(Slot([:],excluding:50) == nil,"Skip absent metadata")
        check(Slot(metadata(5,100,.zero),excluding:50) == nil,"Skip empty frames")
        let a = Slot(valid,excluding:50)!
        let b = Slot(metadata(2,200,base),excluding:50)!
        let c = Slot(metadata(3,200,base.offsetBy(dx:50,dy:40)),excluding:50)!
        let d = Slot(metadata(4,300,base),excluding:50)!
        var cycle = WindowCycle()
        func candidates(_ list: [Slot], _ pid: Int32?, _ forward: Bool) -> [CGWindowID] {
            cycle.candidates(list,active:pid,forward:forward).map(\.id)
        }
        check(candidates([],nil,true).isEmpty,"No windows")
        check(candidates([a],100,false).isEmpty,"One active window")
        check(candidates([a,b,c],100,true) == [2,3],"Forward across apps")
        check(candidates([b,a,c],200,true) == [3,1],"Next window of same app after raise")
        check(candidates([c,b,a],200,true) == [1,2],"Wrap forward")
        check(candidates([a,c,b],100,false) == [3,2],"Wrap backward after reordering")
        check(candidates([c,a,b],200,false) == [2,1],"Backward within same app")
        check(candidates([b,c,a],200,false) == [1,3],"Backward across apps")
        check(candidates([b,d,a,b],200,true) == [4,1],"Drop closed windows, deduplicate and add new ones")
        check(candidates([a,d],500,true) == [1,4],"Desktop can switch to an existing window")
        check(candidates([d,a],nil,false) == [4,1],"No foreground window")
        cycle = WindowCycle()
        check(candidates([d,c,b,a],200,true) == [2,1,4],"Reset and follow actual foreground app")

        func standard(_ frame: CGRect = base, _ main: Bool = false, role: String? = kAXWindowRole,
                      subrole: String? = kAXStandardWindowSubrole, minimized: Bool? = false, modal: Bool? = false) -> Standard? {
            Standard(role:role,subrole:subrole,minimized:minimized,modal:modal,frame:frame,main:main)
        }
        check(standard(role:kAXSheetRole) == nil,"Skip sheets")
        check(standard(subrole:kAXDialogSubrole) == nil,"Skip dialogs")
        check(standard(subrole:kAXFloatingWindowSubrole) == nil,"Skip tool windows")
        check(standard(subrole:nil) == nil,"Skip unknown subroles")
        check(standard(minimized:true) == nil && standard(minimized:nil) == nil,"Skip minimized or unknown windows")
        check(standard(modal:true) == nil,"Skip modal windows")
        let near = standard(base.offsetBy(dx:-0.25,dy:0.75))!, far = standard(c.frame)!
        check(WindowCycle.match(b,visible:[a,b,c],windows:[far,near]) == 1,"Match by PID and geometry within one point")
        check(WindowCycle.match(c,visible:[a,b,c],windows:[near]) == nil,"Reject unmatched geometry")
        check(WindowCycle.match(b,visible:[a,b,c],windows:[near,near]) == nil,"Skip ambiguous windows on other Spaces")
        let stacked = Slot(metadata(5,200,base),excluding:50)!
        let main = standard(base,true)!
        check(WindowCycle.match(b,visible:[a,b,c,stacked],windows:[near,main]) == 1,"Assign main to front of stack")
        check(WindowCycle.match(stacked,visible:[a,b,c,stacked],windows:[near,main]) == 0,"Choose second of stacked windows")
        print("PASS \(checks) synthetic window checks for cycle, visibility, matching and exclusions.")
    }
}
