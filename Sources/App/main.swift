import Cocoa

let resources = Bundle.main.resourceURL!
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
