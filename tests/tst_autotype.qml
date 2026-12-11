import QtQuick
import ".."

Item {
  id: test
  OmarchyBitwarden { id: overlay }

  readonly property var session: ({ status: "unlocked", has_session: true, server_url: "https://vault.example", user_id: "test", lock_generation: "8000000000000000001" })
  readonly property var login: ({ id: "alpha", name: "Login", type_name: "login", login: { username: "user-a", password: "pass-a" } })
  readonly property var card: ({ id: "beta", name: "Card", type_name: "card", card: { number: "4111111111111111" } })
  property var statusProc
  property var listProc

  function check(condition, message) {
    if (!condition) throw new Error(message)
  }

  function findProcess(matches) {
    for (var i = 0; i < overlay.data.length; ++i) {
      var p = overlay.data[i]
      if (p.command && p.command.length && matches(p.command)) return p
    }
    return null
  }

  function typing() { return findProcess(c => c[1] === "type") }
  function notice() { return findProcess(c => c[0] === "omarchy-notification-send") }
  function copying() { return findProcess(c => c[1] === "copy") }
  function isRunning(p) { return Boolean(p && p.running) }

  function reopen(id) {
    if (!overlay.opened) {
      overlay.open("{}")
      statusProc.reply(session)
    }
    overlay.selectedIndex = overlay.filteredItems.findIndex(it => it.id === id)
    check(overlay.selectedItem && overlay.selectedItem.id === id, "fixture cannot select " + id)
  }

  function testLogin() {
    reopen("alpha")
    overlay.requestFieldCopy("primary")
    var p = typing()
    check(isRunning(p), "Enter on a login did not type it")
    check(p.command.join(" ") === "omawarden type alpha --expected-lock-generation 8000000000000000001",
          "wrong command: " + p.command.join(" "))
    check(!overlay.opened, "the overlay would receive the text itself")
    check(!isRunning(copying()), "Enter also copied the password")

    // A second Enter must not mix two logins in one window.
    reopen("alpha")
    overlay.requestFieldCopy("primary")
    check(overlay.opened && overlay.errorMessage !== "", "a second login was accepted while one is being typed")

    p.reply({ ok: true, name: "Login" })
    check(!notice(), "success showed a notification")
  }

  function testErrorsAreShown() {
    reopen("alpha")
    overlay.requestFieldCopy("primary")
    typing().reply({ ok: false, error: "This login has no username.", typed: false })
    var n = notice()
    check(isRunning(n), "the hidden overlay swallowed an error")
    check(n.command.indexOf("This login has no username.") !== -1, "the notification lost the reason")
    n.finish()

    // An engine without the command prints nothing on stdout.
    reopen("alpha")
    overlay.requestFieldCopy("primary")
    typing().stdout.text = ""
    typing().stdout.streamFinished()
    typing().finish()
    check(isRunning(notice()), "an engine without autotype failed silently")
    notice().finish()
  }

  function testOtherKeysStillCopy() {
    reopen("beta")
    overlay.requestFieldCopy("primary")
    check(overlay.opened && !isRunning(typing()), "Enter typed a card")
    check(JSON.parse(copying().lastInput).text === "4111111111111111", "Enter did not copy the card number")
    copying().finish()

    reopen("alpha")
    overlay.requestFieldCopy("password")
    check(overlay.opened && !isRunning(typing()), "copying the password typed it")
    check(JSON.parse(copying().lastInput).text === "pass-a", "the password was not copied")
    copying().finish()
  }

  function testActionPalette() {
    reopen("alpha")
    var actions = overlay.getAvailableActions(overlay.selectedItem)
    check(actions[0].shortcut === "↵" && actions[1].label === "Copy Password" && actions[1].shortcut === "Ctrl+P",
          "the action list shows the wrong keys")
    actions[0].action()
    check(isRunning(typing()) && !overlay.opened, "the first action did not type the login")
    typing().reply({ ok: true, name: "Login" })
  }

  function testSessionChange() {
    // Enter before the status check finishes waits for it.
    overlay.close()
    overlay.open("{}")
    overlay.requestFieldCopy("primary")
    check(overlay.opened && !isRunning(typing()), "typed before the session was checked")
    statusProc.reply({ status: "locked", has_session: true, server_url: session.server_url })
    check(!isRunning(typing()), "typed from a locked vault")
  }

  Component.onCompleted: {
    try {
      overlay.applyConfig({ server_url: session.server_url, remember_last_search: false, check_updates: false })
      overlay.cliHealth = ({ clipboard_available: true })
      overlay.open("{}")
      statusProc = findProcess(c => c.some(arg => arg.indexOf("auth status") !== -1))
      statusProc.reply(session)
      listProc = findProcess(c => c.indexOf("vault") !== -1 && c[c.length - 1] === "list")
      listProc.reply([login, card])
      testLogin()
      testErrorsAreShown()
      testOtherKeysStillCopy()
      testActionPalette()
      testSessionChange()
      console.log("ALL AUTOTYPE TESTS PASSED!")
      Qt.exit(0)
    } catch (e) { console.error(e, e.stack); Qt.exit(1) }
  }
}
