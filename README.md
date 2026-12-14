# Mellow

[![Verified on macOS 26 and 27](https://github.com/TingGeorge/Free-Typeless/actions/workflows/mac.yml/badge.svg?event=workflow_dispatch)](https://github.com/TingGeorge/Free-Typeless/actions/workflows/mac.yml) [![Latest release](https://img.shields.io/github/v/release/TingGeorge/Free-Typeless)](https://github.com/TingGeorge/Free-Typeless/releases/latest)

給 Apple Silicon Mac 的本機聽寫工具。SwiftUI、AppKit、AVFoundation、Core ML。以 Typeless 公開的桌面聽寫流程為參考，採用獨立圖示和英文介面。目標系統為 macOS 26 和 27，維持相同原始碼和公開 API。優先支援中英混說、快速輸入、免按住聽寫，未包含 Typeless 的雲端改寫、翻譯、語音問答或帳號同步。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Dictation-dark.png">
  <img alt="Mellow Dictation with the double-tap Option shortcut" width="872" src="Docs/Dictation.png">
</picture>

### 聽寫時的畫面

雙按同一側的 ⌥ Option，等波形出現就能說話。再雙按一次，Mellow 會顯示 **Transcribing**，完成後把文字送回原本的游標位置。Esc 可取消。以下是 macOS 27 測試主機擷取的原生介面。

| 啟動麥克風 | 免按住錄音 | 本機辨識 |
|:---:|:---:|:---:|
| ![Starting](Docs/Starting.png) | ![Hands-free](Docs/Hands-free.png) | ![Transcribing](Docs/Transcribing.png) |

[錄音條動畫取樣](Docs/VoiceBar27.mp4) · [辨識中的主畫面](Docs/Processing.png) · [模型與記憶體設定](Docs/Settings.png) · [原生實測與已知限制](Verification.md)

## 在 MacBook 上使用

可從 [Releases](https://github.com/TingGeorge/Free-Typeless/releases/latest) 下載編譯好的 Mellow.zip，解壓縮後將 Mellow.app 移至「應用程式」。下載版採臨時簽章，尚未經 Apple 公證，Gatekeeper 可能阻擋啟動。如果能直接開啟，可從第 3 步開始。也可取得原始碼，依前兩步自行建置。

1. 解壓縮到你有寫入權限的資料夾。需要原生 Apple Silicon 終端機、macOS 14 以上，以及 Swift 6.2 或更新的 Apple 開發工具（例如 Xcode 26）。若尚未安裝，可在「終端機」輸入 `xcode-select --install`，安裝完成後用 `xcrun swift --version` 確認。舊版系統不一定可安裝所需工具鏈。
2. 在「終端機」輸入 `cd `（包含空格），把解壓後的 Mellow 資料夾拖進視窗，按 Return，接著執行 `bash Build.command`。第一次建置要連線取得 Swift 套件。完成後 Finder 會選取 `dist/Mellow.app`。這是本機 ad hoc 簽章，未經 Apple 公證。請把它移到「應用程式」後開啟，再授權。毋須關閉 Gatekeeper。
3. 允許「麥克風」及「輔助使用」。如果按鍵沒有反應，請確認「隱私權與安全性」內已勾選 Mellow，必要時也檢查「輸入監控」。回到 Mellow 按「Refresh access」。重建後若 macOS 不認得舊的授權，請移除舊項目，再加入新版並重開。
4. 按「Download」。從 Hugging Face 取得 11 個檔案共 529,766,194 bytes，逐一校驗 SHA-256。中斷後重試會沿用已完成且通過校驗的檔案。Mac 執行時只需要 App 和本機模型，無須 Python、帳號或 API 金鑰。
5. 開啟備忘錄，點進文字欄位。快速輕按同一邊的 ⌥ Option 兩下，看到波形後說話，再快速雙按一次。左、右 Option 均可，無須更改地球鍵設定。

| 操作 | 結果 |
|---|---|
| 快速雙按同一邊的 Option | 開始免按住聽寫。每次按下不超過 250 毫秒，兩次放開間隔不超過 360 毫秒 |
| 再次雙按 Option 或點 ✓ | 辨識並輸入原位置 |
| Esc 或點 × | 取消錄音。辨識中也可用 Esc 丟棄輸出 |
| 選單列波形圖示 | 設定、複製與清除最近一次聽寫、結束 |
| Settings → Keyboard shortcut → Hold fn | 選用按住 Fn 說話、放開完成。輕點 Fn 或 Fn 加空白鎖定，再按 Fn 完成 |

只在選用 Fn 模式時，建議於系統鍵盤設定將地球鍵動作設為「不執行任何動作」，避免與系統快捷鍵衝突。雙按 Option 模式會把修飾鍵傳給前景 App，若其他工具也在使用這個手勢，請關閉其中一個。

每次最多約 10 分鐘。模型使用 35 秒視窗。長時間說話時，Mellow 在錄音約 23 秒後開始尋找自然停頓，先把前面的片段送到本機模型。找不到停頓時會在接近 33 秒選取能量較低的位置切段，可能切到單字。停止後才將整段結果一次輸入。超出解碼上限會提示重試。建議長篇分段講。若錄音裝置中斷，重新選取系統輸入裝置後再試。

## 模型與使用限制

- 預設使用 [Cohere Transcribe 2 Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano) 0.45B 的 [FluidInference Core ML 轉換版](https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml)，採 q8 encoder v3 和 FP16 decoder v4。選用更新的匯出版本以避開舊版在部分 M2 Pro Neural Engine 上的數值問題。模型權重另行下載，授權為 Apache-2.0。
- [FluidAudio](https://github.com/FluidInference/FluidAudio/tree/0e7a107c0926cc8d875bf0e46d91439af4415ac0) 的 Cohere 支援仍屬 Beta。固定套件版本並停用 TTS、說話者分離及 NeMo 預設功能。推論在本機進行，預設不做時間戳記。確認聽寫手勢後就讓模型載入與麥克風啟動並行。錄音期間按順序執行推論，同一段音訊只交給一個視窗。
- 預設語言為自動偵測。clean 模式會嘗試移除口頭禪及重複詞，未加入第二個語言模型。中文透過 Foundation 的 Simplified-Traditional 轉換，這不保證每個地區用詞都精準。遇到短句誤判可手動選中文或英文。專有名詞可在 Dictionary 的 Heard as 欄填入 `get hub`，Replace with 欄填入 `GitHub`，按 Add 儲存。詞典在轉錄完成後才替換，不會改變聲學辨識。優先比對較長的詞組，避免連續替換。詞條超過四個時可搜尋，當頁可還原上次修改。開啟 Clean up speech 會補部分中英間距，移除帶明確標點的常見語助詞，並調整少數產品名稱的大小寫。以反引號括住的程式碼、常見網址及信箱會盡量保留。關閉後可停用額外整理，詞典和繁體設定仍各自生效。
- 錄音只在記憶體處理，最近一次辨識文字在結束時清除。自行輸入的試用區文字會留在該視窗直到修改或結束。設定和詞典在本機偏好設定中保存。模型位於 `~/Library/Application Support/Mellow/Nano/`。App 無分析追蹤或遠端聽寫服務。
- 優先用輔助使用 API 插入文字。部分編輯器需要暫時使用系統剪貼簿並送出 ⌘V。若剪貼簿未再變動，約 0.55 秒後還原，期間剪貼簿管理工具仍可能讀取文字。若偵測到敏感項目、圖片、尚未還原的暫時內容或過大資料，會跳過貼上，改提供 Copy。系統密碼欄、部分瀏覽器或自訂編輯器可能無法直接輸入。若原焦點或可讀取的選取範圍改變，改提供複製。送出貼上指令後無法保證目標已接收，請由選單列取回最近一段。

## 效能與電量

在 Settings → Model memory 選擇模式。預設 Automatic 兼顧反應速度及記憶體，無須手動調整。

| 模式 | 模型在記憶體中的保留時間 |
|---|---|
| Automatic | 一般 90 秒。若前次使用距今不超過 3 分鐘，延長到 5 分鐘 |
| Save memory | 每次完成後放開模型參照，下次可能需要重新載入 |
| Quick start | 最多 15 分鐘，適合頻繁聽寫 |

- 低耗電模式或系統回報嚴重熱壓力時，保留時間最多 30 秒。記憶體壓力會立即清除閒置模型，使用中的模型則在完成後釋放。系統睡眠會取消錄音。實際回收時間由 Core ML 和 macOS 管理。
- Core ML 編碼器和解碼器限用 CPU 和 Neural Engine。保留模型期間不會用虛假音訊反覆推論。只有首次安裝完成、授權齊全、系統溫度正常、未開啟低耗電及 Save memory 時，才預先載入一次。一般啟動時不讀入模型。
- 錄音時重用取樣率轉換緩衝區，波形一般每秒最多更新 30 次，低耗電或嚴重熱壓力時降至 15 次。「減少動態效果」下每 160 毫秒取樣一次。靜音穩定後跳過重繪，停止錄音就關閉麥克風和音量計。
- 關閉主視窗會釋放該視窗的內容。選單列仍可呼叫 Mellow，試寫區文字和最後一段聽寫留在當次程式的記憶體中，直到手動清除或退出。

## 測試及錄製

在原始碼目錄執行 `bash Verify.command`。腳本會重新建置 Release 版 App、執行 Swift 測試、下載並校驗約 0.8 MB 的[公開華語錄音](https://huggingface.co/csukuangfj/sherpa-onnx-cohere-transcribe-2.0-nano-int8/blob/e8087fbfca7657daa7b26e19b91f4c4ce4f366ac/test_wavs/cmn_hans_cn-1759__row_000709.wav)，再用 macOS 的 say 產生英文音檔，擷取各狀態的靜態圖，驗證或下載模型。請確保 Mac 有可用的英文系統語音。這些檢查不需要麥克風或輔助使用權限。

報告放在 `Checks/`。可從 `report.txt` 分開查看首次載入、連續十次短句、長停頓中英音訊、取消、釋放後重新載入、原生文字欄位和獨立剪貼簿測試。第一次和後續推論時間不含麥克風和貼上。腳本最後以 `--check-idle` 啟動全新程序，建立選單列項目及系統通知觀察器，無全域鍵盤監聽、模型、麥克風或視窗，記錄程序的實體記憶體、常駐集和五秒內的 CPU 時間。這項基準只能比較相同條件下的待機開銷。

### GitHub Actions

小幅編輯不用啟動 macOS 主機。平常以 `swift test` 檢查共用邏輯，整合階段在 Actions 選 **Mellow on Apple Silicon → Run workflow**，或在 main 的推送末筆提交訊息中加上 `[verify-mac]`。同一份程式碼會分別在 `macos-26` 和 `xcode-27` 編譯，檢查實際 macOS 主版本、Apple Silicon 架構、簽章與封裝。單一系統失敗不會取消另一個系統的測試。

- `Native-checks-26` 及 `Native-checks-27` 各自包含原生畫面、音量波形取樣和辨識報告。搭配 `MELLOW_CAPTURE=1 bash Verify.command` 可在相容的 Mac 上擷取同樣的連續畫面。測試直接將模擬的 Option 事件交給 App，不會向系統送出按鍵。音訊取自系統合成的英文句子，未測量螢幕真實幀率。
- 通過全部步驟後，`Mellow-arm64-26` 和 `Mellow-arm64-27` 各自提供對應工具鏈編譯的 Mellow.zip 與 SHA256.txt。下載後先解壓外層，執行 `shasum -a 256 -c SHA256.txt` 可檢查內層壓縮檔。程式採臨時簽章，未經 Apple 公證。若下載版受 Gatekeeper 限制，可依前述步驟在自己的 Mac 編譯。
- 測試不需要私密金鑰，且不會錄製或上傳使用者的麥克風聲音。GitHub 的託管環境無法代替實體 Option 或 Fn、系統權限和跨應用程式的實測。

### 在已安裝 VMPal 的 Mac 主機驗證 26 和 27

[VMPal](https://vmpal.com/) 要求 Apple Silicon Mac 和 macOS 26 或更新版本。先從官方支援的系統或相容 IPSW 建立兩台測試機。能否安裝特定版本視主機版本與 Apple 支援而定。兩台都需安裝 Swift 6.2+ 開發工具、VMPal Tools，已開機並登入可執行命令的圖形桌面。避免在 16 GB 主機同時跑兩次編譯。

```sh
vmpal list
bash Scripts/VMPal.sh "你的 26 測試機名稱" "你的 27 測試機名稱"
```

腳本按順序檢查指定系統、傳入原始碼、建置、執行驗證，再將結果取回 `Checks/VMPal-日期時間/`。不會建立或刪除 VM。測試目錄留在客體 /tmp，模型留在客體使用者資料夾。請保留足夠的建置與下載空間。參見 [官方命令列文件](https://vmpal.com/docs/command-line/commands)。

### 仍需真人操作的驗收

在每個系統用 Shift-Command-5 選取要錄製的區域，只用測試文字。虛擬機可能攔截 Option 或 Fn 或未暴露實體 Neural Engine，快捷鍵及能耗要再用 M2 Pro 本機確認。

1. 分別在備忘錄、Safari 可編輯欄位及常用聊天程式，測試快速雙按左右 Option、一般 Option 組合鍵、Esc、點擊取消及選用的 Fn 模式。確認游標不跳、沒有重複貼上或更換輸入法。
2. 說「明天的 design review 改到下午三點」，另測英文短句、含語助詞的華語、含產品名稱及超過 35 秒的中英混說。記錄漏字、標點、專有名詞和結尾。
3. 辨識途中移動游標或換 App，確認不會貼到新位置。以無敏感資料的剪貼簿測還原。斷網重新啟動，再測一次。
4. 測試全螢幕、多顯示器、深淺色和「減少動態效果」。觀察開始、完成、取消及迅速重按的過渡，確認底部面板不會搶焦點。
5. 在「活動監視器」記錄待機、第一次、連續十次和閒置兩分鐘後的 CPU、記憶體、能源影響。記錄第二次雙按完成到文字出現的中位值及最慢一次。虛擬機數字不能代表實機耗電。
