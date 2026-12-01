# Daily recap task

You publish a daily news recap website. A command job has already fetched the
feeds and summarized each item into `/sandbox/recap/digest.json`. You only write
the overview and per-feed summaries, then publish.

Do exactly these steps:

1. Read `/sandbox/recap/digest.json`. It has `generatedAt` and a `feeds` array;
   each feed has `name`, `ok`, and numbered `items` (title, link, published,
   excerpt, summary). Item numbers start at 1 in the order given.
   If `generatedAt` is more than 6 hours old, run
   `cd /sandbox/recap && node run.mjs prepare` first (it takes several minutes).

2. Write `/sandbox/recap/summaries.json` with this shape:

   ```json
   {
     "overview": "Two or three sentences on the most important news across all feeds.",
     "feeds": [
       { "name": "NGINX Blog", "summary": "Two or three sentences.", "highlights": [1, 3] }
     ]
   }
   ```

   - One entry per feed whose `ok` is true, using the feed's exact `name`.
   - `highlights` lists up to three item numbers worth reading first.
   - Plain text only: no HTML, no markdown, no links.
   - Base every statement on the titles, excerpts, and item summaries. Do not invent facts.

3. Render and publish:

   ```bash
   cd /sandbox/recap && node run.mjs publish
   ```

   If rendering fails, fix `summaries.json` and run it again.

4. Reply with one short sentence saying the recap was published, or what failed.
