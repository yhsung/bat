// BatHelper/main.swift
import Foundation

let helper = SMCHelper()
let listener = NSXPCListener(machServiceName: "com.bat.helper")
listener.delegate = helper
listener.resume()
NSLog("bat-helper: listening on com.bat.helper")
RunLoop.main.run()
