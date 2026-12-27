# AGENTS.md (Alant Health website)

The site of Alant Health, `www.alant.health`: a professional portfolio and
news hub covering neurotechnology, medtech and healthcare innovation. Jekyll
on GitHub Pages, theme Clean Blog (custom fork).

## Deployment

- A push to `main` publishes the site.
- Google Analytics 4: the measurement ID is `google_analytics4` in
  `_config.yml`; `_includes/cookie-consent.html` loads it only after the
  visitor accepts cookies.

## Posts

Read `_posts/CLAUDE.md` before adding or editing a post: file name, front
matter, structure, images.

## HTML conventions

| Element        | Convention                                          |
|----------------|-----------------------------------------------------|
| **Bold**       | `<strong>` (never `<b>`)                            |
| **Italic**     | `class="font-italic"` (Bootstrap) or `<em>`         |
| **Blockquotes**| `<blockquote>` for direct quotes                    |
| **Links**      | `<a href="...">` with full URLs                     |
| **Line breaks**| `<br/>` (self-closing with slash)                   |
| **Em dashes**  | `&mdash;`                                           |
| **HR**         | `<hr>` to separate sections                         |
| **Headings**   | `<h3>` for subsections, `<h4>` for sub-subsections  |

## llms.txt

`/llms.txt` follows the [llmstxt.org](https://llmstxt.org/) specification.
Update it when a page is added, when board roles, expertise areas or the
track record change, and when a post is significant ("Recent News", the 3 to 5
most notable items). Do not change its H1.
