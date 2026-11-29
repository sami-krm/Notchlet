import AppKit

// Point d'entrée : app ordinaire, avec son icône dans le Dock et sa barre des menus.
let app = NSApplication.shared
// Ce fichier s'exécute sur le thread principal, mais le compilateur ne peut pas le déduire.
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
