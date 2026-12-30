# Ollama as an alternative to the Apple model

Project Summaries can be written by a model in [Ollama](https://ollama.com) instead of the Apple Foundation Model (#161), so that users can choose their own model and get written summaries without Apple Intelligence. The Apple model stays the default.

- **The address is free**, `http://localhost:11434` by default. The user decides where their Activities are sent; Settings warn when the address is not this Mac.
- **Ollama's cloud models are offered like the others**, marked and with a warning. They run on Ollama's servers even when called at this Mac.
- **Ollama unavailable means the Plain List**, at once and with the reason. The app never falls back to the Apple model: which model writes is the user's choice.

This limits `docs/adr/0001-local-only-storage-with-swiftdata.md`: the data is still stored only on this Mac, but the Activities to summarize, with their durations, the Summary Prompt and the language leave it when the user has selected Ollama at another address or a cloud model.

## What is sent, and when

- The app contacts only the configured address, and only while Ollama is selected and "Summarize with AI" is on: for the list of models (`/api/tags`) when Settings show it and before a run, and for each Project Summary (`/api/chat`).
- It does not follow redirects, which could lead elsewhere, and keeps neither cookies nor a cache.
- A typed address is used only once it is complete (Return, or leaving the field or Settings, but not switching to another app), since half an address may be another computer's.
- Choosing another model, address or source, or turning the model off, ends a run with Ollama: nothing more is sent, and the Project Summaries not written yet stay as they were. With the Apple model, a run that generates still finishes when the model is turned off.

## Consequences

- The app needs the entitlement `com.apple.security.network.client` (`docs/adr/0013-sandboxed-app-without-the-app-store.md`). It allows every outgoing connection, so the limits above are kept by the app, not by the sandbox. `OllamaURLSession` is the only code that connects.
- **Plain HTTP only for this Mac and the local network.** `NSAllowsLocalNetworking` is the narrowest exception that suffices: on macOS 27.3, `localhost`, a private IP address and a `.local` name work with it, while a public host name and a public IP address need HTTPS, which the settings say.
- macOS may ask for access to the local network when the address is another computer's.
- `SummaryGenerator.availability()` is asynchronous, since Ollama's is only known after a request.
- The timeouts are 10 seconds for the list and 5 minutes for an answer, during which Ollama may first have to load the model.
- Ollama's cloud does not enforce the JSON schema of an answer (as of December 2026). The form is therefore described in the prompt too, and a Markdown list is accepted; any other text is a failure, so that no refusal is stored as a summary.
- Not supported: access keys and sign-in, installing or starting Ollama, downloading models, a model per Project.
