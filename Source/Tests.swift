import Foundation

@main struct Tests {
    static var checks = 0
    static func check(_ value: Bool, _ line:Int = #line) {
        precondition(value, "Failure at line \(line)")
        checks += 1
    }
    static func main() {
        let example = "Office’s Mac Mini"
        func matchesTitle(_ s: String) -> Bool { allowedTitle(s, expected:example) }
        check(matchesTitle(example))
        check(!allowedTitle(example, expected:nil))
        check(!allowedTitle(example, expected:""))
        check(allowedTitle("  工作机  ", expected:"工作机"))
        for invalid in ["", " ", "*", "ToDesk", "文件传输", "设置", "a\nb"] {
            check(!allowedTitle(invalid, expected:invalid))
        }
        check(matchesTitle("Office's Mac mini"))
        for other in ["ToDesk","文件传输","Office’s Mac Mini - 设置","Other Mac",""] {
            check(!matchesTitle(other))
        }
        check(singleLine("  \n\r ") == nil)
        check(singleLine("甲\n乙\u{2028}丙") == "甲 乙 丙")
        check(singleLine("a\tb") == nil)
        var s = Session()
        s.begin(left,at:0)
        check(!s.shouldOpen(at:0.1,released:true))
        check(s.shouldOpen(at:0.2,released:false))
        let old = s.epoch
        s.begin(right,at:1)
        check(!s.shouldOpen(at:1.2,released:false))
        check(s.shouldOpen(at:1.2,released:true))
        check(!s.shouldOpen(at:2,released:true))
        s.move(.listening,at:2)
        s.revision = 1
        check(!s.stable(at:5,marked:false,hasText:true))
        s.move(.finishing,at:6)
        check(!s.stable(at:6.5,marked:false,hasText:true))
        check(!s.stable(at:7,marked:true,hasText:true))
        check(!s.stable(at:7,marked:false,hasText:false))
        s.edited = 8.9
        check(!s.stable(at:9,marked:false,hasText:true))
        check(s.stable(at:10,marked:false,hasText:true))
        s.move(.syncing,at:10)
        let id = s.epoch
        func attempt(_ epoch:Int,_ window:Bool=true,_ board:Bool=true,_ clear:Bool=true,_ at:Double=12) -> Bool {
            s.consume(id:epoch,sameWindow:window,sameClipboard:board,clearModifiers:clear,now:at,delay:1.2)
        }
        check(!attempt(old))
        check(!attempt(id,false))
        check(!attempt(id,true,false))
        check(!attempt(id,true,true,false))
        check(!attempt(id,true,true,true,11))
        check(attempt(id))
        check(!attempt(id))
        s.begin(left,at:15)
        s.move(.idle,at:16)
        check(!attempt(s.epoch,true,true,true,20))
        check(optionSide(keyState:false,flags:524576,key:left))
        check(!optionSide(keyState:false,flags:524576,key:right))
        check(optionSide(keyState:false,flags:524608,key:right))
        check(!optionSide(keyState:false,flags:524608,key:left))
        check(!optionSide(keyState:false,flags:256,key:left))
        check(optionSide(keyState:true,flags:256,key:right))
        for focus in [false,true] {
            for fresh in [false,true] {
                for pb in [111,112] {
                    check(canWriteResult(originalCount:111,currentCount:pb,hasFreshText:fresh,verifiedFocus:focus) == (fresh && focus && pb == 111))
                }
            }
        }
        for key in [left,right] {
            for delay in [0.6,1.2,2.0,3.0,5.0] {
                var t = Session()
                t.begin(key,at:0)
                check(t.shouldOpen(at:0.3,released:key==right))
                t.move(.opening,at:0.32)
                t.move(.listening,at:0.5)
                t.revision += 1
                t.edited = 2.0
                t.move(.finishing,at:2.5)
                t.edited = 3.2
                t.revision += 1
                check(!t.stable(at:3.5,marked:false,hasText:true))
                check(t.stable(at:4,marked:false,hasText:true))
                t.move(.restoring,at:4)
                t.move(.syncing,at:4.2)
                let token = t.epoch
                for i in 0...2 {
                    check(t.consume(id:token,sameWindow:true,sameClipboard:true,clearModifiers:true,now:4.2 + delay + Double(i)*0.25 - 0.1,delay:delay) == (i==1))
                }
            }
        }
        // A timeout, focus change, or Escape disarms the pending session.
        for key in [left,right] {
            var u=Session()
            u.begin(key,at:0)
            let expired=u.epoch
            u.move(.syncing,at:2)
            u.move(.idle,at:3.81)
            check(!u.consume(id:expired,sameWindow:true,sameClipboard:true,clearModifiers:true,now:4,delay:1.2))
            u.begin(key,at:5)
            check(!u.stable(at:7,marked:false,hasText:true))
            u.move(.syncing,at:8)
            check(!u.consume(id:expired,sameWindow:true,sameClipboard:true,clearModifiers:true,now:9.3,delay:1.2))
            let current=u.epoch
            check(u.consume(id:current,sameWindow:true,sameClipboard:true,clearModifiers:true,now:9.3,delay:1.2))
            check(!u.consume(id:current,sameWindow:true,sameClipboard:true,clearModifiers:true,now:9.4,delay:1.2))
        }
        print("PASS \(checks) checks")
    }
}
