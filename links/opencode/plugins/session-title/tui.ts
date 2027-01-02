// Adds "Regenerate session title" to the command palette. It runs /retitle from server.ts.

export default {
  id: "session-title",
  setup(context: any) {
    function notify(message: string, variant: string) {
      context.ui.toast.show({ title: "Regenerate session title", message, variant })
    }

    context.keymap.layer(() => ({
      // Reachable from the palette and prompt, not only the base input mode.
      mode: "global",
      commands: [{
        id: "session.regenerate-title",
        title: "Regenerate session title",
        group: "Session",
        palette: true,
        enabled: () => context.ui.router.current().type === "session",
        async run() {
          const route = context.ui.router.current()
          if (route.type !== "session") return
          context.ui.dialog.clear()
          notify("Retitling in background.", "info")
          try {
            await context.client.session.command({ sessionID: route.sessionID, name: "retitle", text: "" })
          } catch (error) {
            notify(`Could not regenerate title: ${error instanceof Error ? error.message : String(error)}`, "error")
          }
        },
      }],
    }))
  },
}
