# Inkwell

A macOS writing client built with CNC and the official EmDash 1.8 Node blog
template. The public website, admin and SQLite database live in `web/`.
The native app uses a sidebar for navigation, a Markdown editor and a
separate publication confirmation.

## Start the blog

Use Node 26 and the CNC prerequisites in the repository README. On a fresh
checkout, run these commands from the repository root.

```sh
cd examples/inkwell/web
npm ci
test -f .env || npx emdash secrets generate --write .env
npm run dev -- --host 127.0.0.1 --port 4321
```

Open [EmDash Admin](http://127.0.0.1:4321/_emdash/admin) and complete the
owner setup. Use the blog seed with the posts collection. Keep the encryption
key, SQLite files and uploads private. The [public blog](http://127.0.0.1:4321/)
uses the same database. The development server must stay on loopback.
Use `npx astro dev stop` from the web directory to stop a background server.

## Start the native client

From the repository root run `examples/inkwell/run`. The launcher compiles
the desktop app, then runs it from the repository root so the worker can
locate the web project's EmDash CLI. Node and web dependencies are required.

1. Select **Connect EmDash** and **Sign in with browser**. Enter the code
   shown by macOS on the EmDash authorization page. Sign in with the owner
   account and approve the request. EmDash CLI manages its credentials in
   `~/.config/emdash/auth.json`. **Resume session** reuses those credentials.
   **Sign out** signs the CLI out of this instance as well.
2. **Local development** uses the CLI's development authentication on
   loopback only. Disconnect returns to the editor without revoking OAuth.
3. Use Command-N to compose and Command-S to save. A first connection
   preserves unsaved text. Press Save draft again after connecting.
4. Preview supports headings, bullets and paragraphs. Save before publishing.
   Confirm **Publish now** to make the saved revision visible on the site.

For a trusted HTTPS instance with the same schema, set `INKWELL_URL` to its
origin before starting the launcher. Check the selected account and site
before publishing. The CLI device flow requests admin scope.

## Limits

Manual save only. Unsaved edits are held in memory. Copy edits before
reloading a conflicting revision. The CLI converts Markdown to Portable Text.
Use Admin for complex formatting, media, scheduled posts, tags and deletion.
The client blocks saves for unsupported embedded blocks and annotations.
The preview approximates the article and does not render the site theme.

## Verify

```sh
python3 packages/platform/macos/build.py test examples/inkwell/desktop -out:build/inkwell-test
npm --prefix examples/inkwell/web run build
```

The optional integration test **creates and updates a draft**. Run it only
against a disposable EmDash blog on port 4439 with setup complete and a
sample post. The preview writes build/preview.png and logs the test model.

```sh
INKWELL_URL=http://127.0.0.1:4439 python3 packages/platform/macos/build.py test examples/inkwell/desktop -define:INKWELL_FIXTURE=true -out:build/inkwell-fixture-test
INKWELL_URL=http://127.0.0.1:4439 examples/inkwell/run --smoke
```
