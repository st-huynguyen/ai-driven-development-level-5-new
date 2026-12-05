# Level 5 · Enforcement: bốn lớp kiểm tra

Nguồn sự thật là [`wiki.html`](../wiki.html) ở thư mục gốc repo. Tài liệu này mô tả cách wiki được hiện thực trong repo; khi hai bên lệch nhau, sửa code và tài liệu theo wiki.

Mục tiêu L5: chuyển quy tắc từ "ghi trong file hướng dẫn và hy vọng agent làm theo" sang "máy kiểm tra, không thể quên, không thể bỏ qua".

- **Chỉ số tốc độ:** comment "cơ học" (format, lint, thiếu type, test hỏng) trong review của người = **0 mỗi PR**
- **Chỉ số chất lượng:** lỗi lint, type hoặc secret lọt tới CI = **0**

## Tổng quan

| Lớp              | Khi nào                    | Chạy ở đâu        | Bypass được? |
| ---------------- | -------------------------- | ----------------- | ------------ |
| 1 · Agent hooks  | Agent dùng tool            | Session của agent | Có           |
| 2 · Git hooks    | `git commit`, `git push`   | Máy dev           | Có           |
| 3 · CI gate      | Mở / cập nhật pull request | GitHub Actions    | Không        |
| 4 · Merge policy | Merge vào `main`           | GitHub server     | Không        |

Lớp local phản hồi nhanh (giây), lớp server quyết định (phút). Các lớp bổ sung cho nhau chứ không thay thế nhau.

### Thứ tự cài đặt

Cài sai thứ tự có thể tự chặn chính mình, ví dụ bật ruleset khi CI chưa chạy thì mọi PR đều kẹt.

1. Dọn code cũ: sửa hết lỗi lint, type, test; bỏ các comment tắt check; quét lịch sử commit bằng `gitleaks git`.
2. Cài lớp 1.
3. Cài lớp 2, lớp 3 và phần chống lách trong cùng một PR, CI chạy ngay trên PR đó.
4. Merge PR khi CI xanh.
5. Bật lớp 4 sau cùng.

---

## Lớp 1 · Agent hooks

_Chạy trong session của agent._

**Cấu hình:** `.claude/settings.json` → `permissions.deny` và `hooks`.

### `permissions.deny`: rule có sẵn của Claude Code

Mỗi lần agent dùng tool, Claude Code so với danh sách rule, khớp thì chặn, không cần script.

- `Read(...)` cho `.env`, `.env.local`, `.env.*.local`, `.env.development`, `.env.production`, `.env.test`: chặn đọc file env. Chỉ liệt kê tên file thật, không dùng `.env.*`, để file mẫu `.env.example` vẫn đọc được
- `Edit(.git/hooks/**)`, `Edit(**/lefthook-local.*)`: chặn sửa git hook cục bộ, vì thay đổi này tắt ngầm lớp 2 mà không hiện trong PR

### `PreToolUse`: chặn trước khi agent kịp làm

Chặn những hành động không thể hoàn tác và những chỗ `permissions.deny` bỏ sót. Script kết thúc với `exit 2`: tool không được chạy, lý do bị chặn được gửi lại cho agent.

| Nhóm                 | Ví dụ bị chặn                                                                    | Script                                             |
| -------------------- | -------------------------------------------------------------------------------- | -------------------------------------------------- |
| Destructive commands | `rm -rf`, `git push --force`, `git reset --hard`                                 | `.claude/hooks/guard-bash.sh` (`Bash`)             |
| Bỏ qua git hook      | `--no-verify`, `git commit -n`, `LEFTHOOK=0`, `LEFTHOOK=false`, `core.hooksPath` | `guard-bash.sh` (`Bash`)                           |
| Đọc secret           | `cat .env`, tool `Read` hoặc `Grep` vào `.env*`                                  | `guard-bash.sh`, `guard-files.sh` (`Read`, `Grep`) |

- Lệnh gọi gián tiếp cũng bị chặn: qua `xargs`, `sudo`, `env`, `/bin/rm`, `git -C <dir>`
- `--no-verify` hay `LEFTHOOK=0` nằm trong chuỗi có dấu cách (ví dụ commit message) không bị chặn. `git push -n` là chạy thử nên vẫn được phép
- File mẫu `.env.example`, `.env.sample`, `.env.template` không bị chặn. Logic nhận diện tên file env nằm ở `.claude/hooks/env-names.sh`
- Test: `bash .claude/hooks/test-guards.sh`

### `PostToolUse`

Chạy sau khi tool đã chạy xong, nên chỉ kiểm tra được chứ không chặn được. Hiện chưa dùng, khai báo rỗng (`"PostToolUse": []`). Format và lint được kiểm tra ở lớp 2 (`pre-commit`) và lớp 3 (job `lint`).

---

## Lớp 2 · Git hooks

_Chạy trên máy dev, áp dụng cho cả người lẫn agent._

**Cấu hình:** `lefthook.yml`, cài bởi `pnpm install` (script `prepare`). Máy dev cần cài gitleaks: `brew install gitleaks`.

- **`pre-commit`** (< 30 giây), trên file đã stage, file được sửa tự stage lại. Các job chạy lần lượt vì prettier và eslint cùng ghi vào một file:
  - `prettier --write --ignore-unknown`
  - `eslint --fix --max-warnings 0` (file JS/TS)
  - `gitleaks git --pre-commit --staged --ignore-gitleaks-allow`: secret không bao giờ được vào lịch sử git
- **`pre-push`** (< 2 phút), trên toàn project:
  - `pnpm typecheck` (`next typegen && tsc --noEmit`)
  - `pnpm test` (`vitest run`)

---

## Lớp 3 · CI gate

_Chạy trên GitHub Actions mỗi khi mở hoặc cập nhật pull request, và khi push vào `main`._

**Cấu hình:** `.github/workflows/ci.yml`; cài pnpm, Node theo `.nvmrc` và dependencies ở `.github/actions/setup/action.yml`.

Các job chạy song song (5–10 phút). Mỗi job là một status check trên PR, tên check = tên job. Push commit mới khi CI đang chạy thì lần chạy cũ bị huỷ.

Action được pin theo commit SHA đầy đủ (tag ghi trong comment), vì tag có thể bị dời sang commit khác: rule `github-actions-mutable-action-tag` của semgrep báo lỗi khi action chỉ pin theo tag.

### 3a · Chất lượng

| Job         | Làm gì                                                | Command                                           |
| ----------- | ----------------------------------------------------- | ------------------------------------------------- |
| `lint`      | Format và lint toàn project, warning cũng tính là lỗi | `pnpm format:check`, `pnpm lint --max-warnings 0` |
| `typecheck` | Sinh type route Next.js, rồi kiểm tra type            | `next typegen`, `tsc --noEmit`                    |
| `test`      | Chạy toàn bộ test                                     | `vitest run`                                      |
| `build`     | Build bản production                                  | `pnpm build`                                      |

### 3b · Bảo mật

| Job                 | Lo rủi ro gì          | Cách chạy                                                                                                        |
| ------------------- | --------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `gitleaks`          | Secret                | `gitleaks git --ignore-gitleaks-allow`: quét các commit của PR; push vào `main` thì quét toàn bộ lịch sử         |
| `semgrep`           | Code nguy hiểm (SAST) | Image `semgrep/semgrep`, `semgrep scan --error --disable-nosem` với `p/typescript`, `p/react`, `p/owasp-top-ten` |
| `dependency-review` | Package có lỗ hổng    | `actions/dependency-review-action`, chỉ trên PR, `fail-on-severity: high`                                        |

---

## Lớp 4 · Merge policy

_Chạy trên GitHub server._

**Cấu hình:** `.github/rulesets/main-protection.json` (ruleset áp lên nhánh `main`) và `.github/CODEOWNERS`.

- Bắt buộc qua pull request, không push thẳng vào `main`
- Cấm force push và xoá nhánh `main`
- Ít nhất 1 approve, người push cuối không tự duyệt
- PR sửa file trong `CODEOWNERS` phải có code owner duyệt
- 7 check phải xanh: `lint`, `typecheck`, `test`, `build`, `gitleaks`, `semgrep`, `dependency-review`

### Áp dụng ruleset (owner làm)

GitHub không tự đọc file JSON, owner phải áp dụng. Không sửa ruleset trên UI mà không cập nhật file.

- Tạo lần đầu: Settings → Rules → Rulesets → New ruleset → **Import a ruleset** → chọn file, hoặc `gh api -X POST repos/<owner>/<repo>/rulesets --input .github/rulesets/main-protection.json`
- Cập nhật: `gh api -X PUT repos/<owner>/<repo>/rulesets/<id> --input .github/rulesets/main-protection.json` (lấy `<id>` bằng `gh api repos/<owner>/<repo>/rulesets`)
- Khi PR đổi tên hoặc xoá một check bắt buộc, áp dụng ruleset mới **trước** khi merge PR đó, nếu không PR chờ mãi check không còn tồn tại

---

## Chống lách

### Tắt rule bằng comment

| Tool       | Comment lách                                    | Cách chặn                                                                                       |
| ---------- | ----------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| ESLint     | `/* eslint rule: "off" */`, `eslint-disable`    | `linterOptions.noInlineConfig: true` trong `eslint.config.mjs`: comment bị bỏ qua và bị báo lỗi |
| TypeScript | `@ts-ignore`, `@ts-expect-error`, `@ts-nocheck` | Rule `@typescript-eslint/ban-ts-comment` cấm cả ba, kể cả `@ts-expect-error` có ghi lý do       |
| semgrep    | `nosemgrep`                                     | Cờ `--disable-nosem`                                                                            |
| gitleaks   | `gitleaks:allow`                                | Cờ `--ignore-gitleaks-allow`                                                                    |

### Sửa file cấu hình

Agent không tắt được rule bằng comment thì có thể sửa chính file config (xoá `noInlineConfig`, thêm `.semgrepignore`, xoá job khỏi `ci.yml`…). Những file này nằm trong `.github/CODEOWNERS`: config lint, type, format, test, `package.json`, file ignore của scanner, `.claude/`, `lefthook.yml`, `.github/`, `CLAUDE.md`, `AGENTS.md` và `wiki.html`. Ruleset bắt code owner duyệt, nên PR sửa chúng không merge được khi owner chưa duyệt. Có hai owner (`@st-huynguyen`, `@bd-huynguyen`) để duyệt chéo, vì GitHub không cho tác giả tự approve PR của mình.
