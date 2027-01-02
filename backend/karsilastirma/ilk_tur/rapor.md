# LLM comparison: study coach

| Model | Scenarios | Understood the student | Valid plan, 1st try | Valid plan, after self-fix | Median time | Tokens / plan |
|---|---|---|---|---|---|---|
| gemini:gemini-3.5-flash-lite | 20 | 19/20 | 18/20 | 20/20 | 8.1 s | 5767 |
| groq:openai/gpt-oss-120b | 20 | 16/20 | 9/20 | 17/20 | 6.3 s | 7949 |
| groq:qwen/qwen3.8-27b (incomplete, not ranked) | 1 | 1/1 | 0/1 | 1/1 | 7.5 s | 8647 |
| gemini:gemini-3.6-flash (incomplete, not ranked) | 1 | 1/1 | 1/1 | 1/1 | 38.6 s | 5584 |
