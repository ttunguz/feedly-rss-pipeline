# Feedly RSS Ingestion Pipeline

Automated pipeline to ingest RSS feeds from Feedly, extract startup URLs, validate them via Harmonic API, & generate reports.

## Features

- ✅ Fetch all RSS feed articles from Feedly via OAuth
- ✅ Extract URLs from article content (HTML parsing)
- ✅ Filter out news sites, social media, CDNs (domain blocklist)
- ✅ Validate startups via Harmonic API (founded <3 years, funding <$50M)
- ✅ Check if already exists in Attio CRM (prevent duplicates)
- ✅ Generate markdown reports with qualifying startups
- ✅ Structured logging to file & console

## Phase 1 : Dry Run Mode (Current)

This implementation outputs to markdown reports ONLY. No companies are added to Attio CRM.

## Installation

```bash
cd ~/Documents/coding/feedly
bundle install
```

## Configuration

Create `.env` file (already created) :
```bash
FEEDLY_ACCESS_TOKEN=your_token_here
FEEDLY_REFRESH_TOKEN=your_refresh_token_here
FEEDLY_USER_ID=your_user_id_here
```

## Usage

Run the pipeline :
```bash
cd ~/Documents/coding/feedly
ruby cli.rb
```

Options :
```bash
ruby cli.rb --max-articles 200       # Fetch up to 200 articles (default: 100)
ruby cli.rb --output-dir ./reports   # Custom output directory
ruby cli.rb --help                   # Show help
```

## Output

**Markdown Report :**
```
~/Documents/coding/feedly/reports/YYYY-MM-DD-qualifying-startups.md
```

**Log File :**
```
~/Documents/coding/feedly/logs/feedly-YYYY-MM-DD.log
```

## Report Format

```markdown
# Feedly RSS Ingestion Report
**Date:** 2026-01-30 05:35:00

## Summary
- **Articles Processed:** 100
- **URLs Extracted:** 342
- **Qualifying Startups:** 12

## Qualifying Startups

### 1. example-startup.com
- **Name:** Example Startup Inc
- **Description:** AI-powered analytics platform
- **Founded:** 2024-03-15
- **Funding:** $5M
- **Location:** San Francisco, CA
- **URL:** https://example-startup.com
```

## Pipeline Flow

1. **Feedly Client** → Fetch articles via `/v3/streams/contents`
2. **URL Extractor** → Parse HTML, extract domains, filter blocklist
3. **Attio Checker** → Check if domain already exists in CRM (via Code Mode API)
4. **Startup Validator** → Query Harmonic for founded date & funding (via Code Mode API)
5. **Report Generator** → Output markdown with qualifying startups

## Next Steps (Phase 2)

After reviewing dry run reports :
- Add `--write-to-attio` flag to enable CRM writes
- Setup launchd daemon for daily automation
- Add email notifications

## Architecture

```
feedly/
├── .env                    # API credentials
├── cli.rb                  # Command-line interface
├── lib/
│   ├── feedly_client.rb    # Feedly API client
│   ├── url_extractor.rb    # HTML parsing & URL extraction
│   ├── startup_validator.rb # Harmonic validation
│   ├── attio_checker.rb    # Attio CRM lookup
│   └── pipeline.rb         # Main orchestrator
├── reports/                # Markdown reports
│   └── YYYY-MM-DD-qualifying-startups.md
└── logs/                   # Execution logs
    └── feedly-YYYY-MM-DD.log
```

## Rate Limiting

- 0.5 second delay between Harmonic API calls
- Handles Feedly rate limits (429 responses)
- Exponential backoff for retries (TODO)

## Error Handling

- Invalid domains → skipped with log message
- Harmonic API errors → marked as invalid with reason
- Attio API errors → marked as "unknown" (fail-safe)
- HTTP errors → logged & raised with context
