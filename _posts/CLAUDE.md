# Posts

Loaded when working under `_posts/`. Jekyll skips this file: its name is not
that of a post.

## File Naming

Posts **must** follow Jekyll's required naming convention:

```
YYYY-MM-DD-slug.html
```

- Date format: `YYYY-MM-DD` (e.g., `2026-02-25`)
- Slug: lowercase, hyphen-separated, descriptive (e.g., `clee-tech-eu`)
- Extension: `.html` (all posts use raw HTML, not Markdown)
- **No spaces** in filenames — Jekyll will not process files that don't match this pattern

Examples:
- `2026-02-25-clee-tech-eu.html`
- `2025-03-21-clee-venture-kick.html`
- `2008-11-20-renishaw-acquisition-i.html`

## Front Matter

Every post requires this YAML front matter:

```yaml
---
layout: post
title: "Post Title Here"
subtitle: "Optional subtitle"        # optional
date: YYYY-MM-DD
background: '/img/bg-alanthealth.jpg'
---
```

| Field        | Required | Notes                                                       |
|--------------|----------|-------------------------------------------------------------|
| `layout`     | **Yes**  | Always `post`                                               |
| `title`      | **Yes**  | Wrapped in double quotes                                    |
| `subtitle`   | No       | Short summary; displayed below title in post header         |
| `date`       | **Yes**  | `YYYY-MM-DD` format, no time or timezone                    |
| `background` | **Yes**  | Default: `'/img/bg-alanthealth.jpg'`; can use post-specific |
| `author`     | No       | Not typically used; defaults to site author ("Alant Health") |

**Do not use**: `tags`, `categories`, `permalink`, or other front matter fields —
they are not part of the site's design.

## Post Content Structure

Posts are **plain HTML** (not Markdown). The typical structure is:

```html
<!-- 1. Optional source/byline header -->
<div class="mb-4">
  <h3 class="font-weight-bold">Source Name</h3>
  <p class="font-italic">By Author — Date</p>
</div>

<!-- 2. Optional featured image -->
<figure>
  <img src="/img/posts/image-name.png" alt="Descriptive alt text">
  <figcaption>Optional caption</figcaption>
</figure>

<!-- 3. Body text — sequence of <p> tags -->
<p>Article body text with <a href="https://example.com">inline links</a>.</p>

<!-- 4. Optional blockquotes for direct quotes -->
<blockquote>
  <p>"Quote text here."</p>
</blockquote>

<!-- 5. Optional subsections -->
<h3>Section Heading</h3>
<p>Section content...</p>

<!-- 6. Optional embedded LinkedIn post -->
<iframe src="https://www.linkedin.com/embed/feed/update/urn:li:share:XXXXX"
  height="800" width="504" frameborder="0" allowfullscreen=""
  title="Embedded post"></iframe>

<!-- 7. Optional source attribution -->
<p><strong>Source:</strong> <a href="https://example.com/article">Source Name</a></p>
```

## Post Types

| Type                  | Description                                         |
|-----------------------|-----------------------------------------------------|
| **Press Release**     | Full article text, source header, source attribution |
| **LinkedIn Embed**    | Brief intro + `<iframe>` embedding a LinkedIn post   |
| **Formal PR**         | Dateline format, blockquotes, media contacts section |

## Images

### Storage

- **Post images**: `/img/posts/` — all post-specific images go here
- **Site backgrounds**: `/img/` — site-wide background images

### Naming

- Lowercase, hyphen-separated, descriptive
- Examples: `cleemedical-tech-eu.png`, `rhovica-founders.jpg`, `neuromate-peru-team.png`
- Accepted formats: `.jpg`, `.png`, `.webp`

### Referencing

Always use **absolute paths from site root**:

```html
<img src="/img/posts/image-name.png" alt="Descriptive alt text">
```

### Image Markup

Preferred pattern using `<figure>`:

```html
<figure>
  <img src="/img/posts/image-name.png" alt="Descriptive alt text">
  <figcaption>Optional caption text</figcaption>
</figure>
```

Alternative with Bootstrap classes:

```html
<div class="text-center">
  <img class="img-fluid rounded mb-4" src="/img/posts/image-name.png" alt="...">
  <p class="caption">Caption text</p>
</div>
```

### Downloading External Images

When creating a post from an external article, **always download images locally**
to `/img/posts/` rather than hotlinking to external URLs.

## Before pushing

- Add the source at the bottom when the content comes from elsewhere.
- Add a significant post to "Recent News" in `llms.txt`.
- Test locally with `bundle exec jekyll serve` if possible.
