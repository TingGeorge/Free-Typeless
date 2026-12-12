# Mellow 驗證紀錄

## 原生驗證範圍

使用 GitHub Actions 的標準 Apple Silicon 主機，分別用 `sw_vers` 及 `uname -m` 確認實際作業系統與架構。兩版共用相同程式碼、macOS 14 部署下限及模型。測試結果只代表各次執行的環境，無法換算為特定筆電的功耗或延遲。

### 整合過程

- [第一輪](https://github.com/TingGeorge/Free-Typeless/actions/runs/48993006501)在 macOS 26 找出專案和 FluidAudio 的 Language 型別衝突，後續已限定模組名稱。
- [第二輪](https://github.com/TingGeorge/Free-Typeless/actions/runs/48993389481)在 macOS 26.7.3 和 27.0.1 都完成編譯、簽章、9 項單元測試、畫面擷取、Core ML 模型下載與英文轉錄。中文合成音訊沒有可用結果，兩個工作都正確停止出包。後續改用同一段 SHA-256 校驗的華語自然錄音，另記錄音訊長度和峰值。
- 原生截圖顯示「設定」的開關置中錯位，深色模式的輸入提示也偏淡。後續調整控制項對齊方式、提升對比、補上狀態指示器及設定捷徑。拆分測試建置，避免單元測試重編完整的 FluidAudio。
- 本機以 Swift 6.2.3 驗證快捷鍵事件與聽寫狀態的銜接。新案例涵蓋 Fn 加方向鍵及修飾鍵、空白鍵重複、Esc 取消和事件中斷後恢復。

## 早期 Linux 原型驗證

| 項目 | 實際結果 |
|---|---|
| Swift 共用程式 | Debug、Release 各執行 9 項 XCTest，均通過。涵蓋長按、輕點、空白鍵鎖定、取消後的過期結果、重複事件、繁體混排、詞典、檔案清單、波形衰減。 |
| Mac 程式碼 | Swift 前端語法解析通過。以啟用 Mac 相依項的 manifest 副本執行 dump-package，確認 FluidAudio revision 和空白 traits。查驗指定 Git commit 存在。原生編譯結果另列於上方。 |
| 模型檔案 | 核對 FluidInference 倉庫 98f452ae43451bd13c66d9a9ef697f439c5e8a61 中 q8 encoder v3、decoder v4 及詞表共 11 個檔案。以外部程式下載並計算 SHA-256，全數符合專案清單。此步未執行 App 內的 URLSession 下載流程。 |
| 互動原型 | 以真正的 Swift Session、Waveform 和 Transcript 驅動瀏覽器重繪的介面，使用鍵盤事件替代硬體 Fn，測試按住、放開、完成、輕點、取消、點擊完成。音量取自公開中文錄音。輸入文字與辨識時間為示範值。擷取 325 幀，輸出 1280 × 720、30 fps、約 10.8 秒無聲 MP4。 |
| 介面修正 | 檢查畫面後，免按住模式加入鎖頭，波形從同步伸縮改為短暫保留最近五個音量樣本。錄音時以 30 Hz 更新，停止後撤銷計時器。影片中放大錄音條以便觀看。 |
| 腳本 | bash 語法通過。VMPal 以模擬 CLI 覆蓋成功、客體命令失敗、版本傳反，退出狀態符合預期。 |

## 額外的本機模型測試

採 [sherpa-onnx 轉換的 Cohere Transcribe 2 Nano INT8](https://huggingface.co/csukuangfj/sherpa-onnx-cohere-transcribe-2.0-nano-int8/tree/e8087fbfca7657daa7b26e19b91f4c4ce4f366ac) 和 ONNX Runtime 1.32.0 CPU，手動實作 16 kHz log-Mel 前處理與貪婪解碼，使用自動語言、標點和 clean 提示。這套執行環境只用於測試，Mac App 不包含它。以下耗時為單次 Linux 執行，排除模型載入，不能換算成 M2 Pro 效能。

| 輸入 | 長度 | 辨識耗時 | 觀察 |
|---|---:|---:|---|
| en_us-1671__row_000110.wav | 10.02 秒 | 0.56 秒 | 產生有標點英文 |
| cmn_hans_cn-1759__row_000709.wav | 25.02 秒 | 1.43 秒 | 產生中文，含拉丁字母人名。不同片段的人名拼法不穩定 |
| 合成英文 design review | 1.40 秒 | 0.15 秒 | 輸出 Design review. |
| 中文 0–3.45 秒＋英文＋同段中文 6–13 秒 | 11.85 秒 | 0.70 秒 | 辨識出 design review，中文人名有誤 |
| 中文 7.5–11.4 秒＋英文＋同段中文 13.2–16.6 秒 | 8.70 秒 | 0.51 秒 | 漏掉英文，改為逐字模式或更改該片語音量仍有遺漏 |

英文片語由 FFmpeg flite 的 slt 合成。拼接不同講者的音訊只能暴露可能的漏詞，無法得出自然混說錯誤率。個人詞典可以替換錯字，無法還原整段漏詞。未對原廠測試集跑 WER。

## 尚未驗證

GitHub 託管主機無法驗證實體麥克風、真實 Fn 鍵與系統快捷鍵衝突、使用者在系統設定中授權、第三方 App 的輔助使用與剪貼簿行為，也不能代表 M2 Pro 的 Neural Engine 與電池耗用。下載版採本機臨時簽章，沒有 Apple Developer ID 公證。另附 VMPal 腳本供有相容主機時重現，這次的原生測試使用 GitHub 主機。
