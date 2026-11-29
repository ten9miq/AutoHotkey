// Isolated Sakura Editor experiment. Never install into the user's normal profile.
#define WIN32_LEAN_AND_MEAN
#define INITGUID
#include <windows.h>
#include <initguid.h>
#include <msctf.h>
#include <imm.h>
#include <inputscope.h>
#include <stdarg.h>
#include <stddef.h>

inline void* operator new(size_t, void* address) noexcept { return address; }

namespace {
const CLSID kThreadMgr = {0x529a9e6b,0x6587,0x4f23,{0xab,0x9e,0x9c,0x7d,0x68,0x3e,0x3c,0x50}};
const IID kUnknown = {0,0,0,{0xc0,0,0,0,0,0,0,0x46}};
// Older MinGW msctf.h omits this Windows SDK compartment identifier.
const GUID kConversionMode = {0xccf05dd8,0x4a87,0x11d7,{0xa6,0xe2,0x00,0x06,0x5b,0x84,0x43,0x5c}};
const UINT kAuditMessage = WM_APP + 0x361;
const UINT kResetContextMessage = WM_APP + 0x363;
const UINT kCheckSymbolStageMessage = WM_APP + 0x365;
const wchar_t kProbeClass[] = L"CodexSakuraTsfProbeWindow";
HMODULE g_module;
HMODULE g_hold;
HWND g_window;
HWND g_editor;
HHOOK g_getHook;
HHOOK g_callHook;
ITfThreadMgr* g_manager;
TfClientId g_client;
bool g_activated;
bool g_initializedCom;
bool g_pending;
bool g_busy;
bool g_shiftWord;
int g_mode; // 0: audit, 1: TSF SetText, 2: IMM bridge, 3: TSF mode, 4: scope, 5: fresh context
bool g_restoreMode;
LONG g_originalMode;
HWND g_scopedEditor;
HWND g_contextEditor;
HIMC g_originalContext;
HIMC g_createdContext;
bool g_autoShiftEligible;
bool g_autoRestoreJapanese;
DWORD g_autoJapaneseMode;
DWORD g_commits;
DWORD g_session;
wchar_t g_expected[256];
UINT g_expectedLength;
wchar_t g_logPath[MAX_PATH];

bool SameGuid(REFGUID a, REFGUID b) {
    const DWORD* x = reinterpret_cast<const DWORD*>(&a);
    const DWORD* y = reinterpret_cast<const DWORD*>(&b);
    return x[0]==y[0] && x[1]==y[1] && x[2]==y[2] && x[3]==y[3];
}

void Log(const char* format, ...) {
    if (!g_logPath[0]) return;
    char body[1024], line[1200];
    va_list args;
    va_start(args, format);
    wvsprintfA(body, format, args);
    va_end(args);
    int size = wsprintfA(line, "tick=%lu pid=%lu tid=%lu session=%lu %s\r\n",
        GetTickCount(), GetCurrentProcessId(), GetCurrentThreadId(), g_session, body);
    HANDLE file = CreateFileW(g_logPath, FILE_APPEND_DATA, FILE_SHARE_READ|FILE_SHARE_WRITE,
        nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file != INVALID_HANDLE_VALUE) {
        DWORD written;
        WriteFile(file, line, size, &written, nullptr);
        CloseHandle(file);
    }
}

bool IsEditor(HWND window) {
    if (!window || GetWindowThreadProcessId(window, nullptr) != GetCurrentThreadId()) return false;
    wchar_t name[64];
    if (!GetClassNameW(window, name, 64)) return false;
    return name[0]=='S' && name[1]=='a' && name[2]=='k' && name[3]=='u'
        && name[4]=='r' && name[5]=='a' && name[6]=='V' && name[7]=='i';
}

HWND CurrentEditor() {
    HWND focus = GetFocus();
    return IsEditor(focus) ? focus : nullptr;
}

void QueueAudit() {
    if (g_window && !g_pending && !g_busy) {
        g_pending = true;
        PostMessageW(g_window, kAuditMessage, 0, 0);
    }
}

struct Composition {
    wchar_t text[256];
    LONG length;
    LONG cursor;
    bool input;
};

bool ReadComposition(HIMC context, Composition& value) {
    value.length = 0;
    LONG size = ImmGetCompositionStringW(context, GCS_COMPSTR, nullptr, 0);
    if (size <= 0 || size > 510 || size % 2) return false;
    LONG copied = ImmGetCompositionStringW(context, GCS_COMPSTR, value.text, size);
    if (copied != size) return false;
    value.length = size / 2;
    value.text[value.length] = 0;
    value.cursor = ImmGetCompositionStringW(context, GCS_CURSORPOS, nullptr, 0);
    BYTE attributes[256];
    LONG count = ImmGetCompositionStringW(context, GCS_COMPATTR, attributes, sizeof(attributes));
    value.input = count == value.length;
    for (LONG i=0; value.input && i<count; ++i)
        if (attributes[i] != ATTR_INPUT && attributes[i] != ATTR_TARGET_NOTCONVERTED) value.input=false;
    return true;
}

// Only expose whether the expected test text and cursor match, plus the IME mode.
// The message transports integer values and never returns arbitrary composition text.
LRESULT CheckSymbolStage(HWND editor, WPARAM request) {
    const unsigned stage = static_cast<unsigned>(request) & 0xff;
    const unsigned symbol = static_cast<unsigned>(request) >> 8;
    if (editor != CurrentEditor() || stage > 5 || (symbol != 0x21 && symbol != 0x22))
        return 0;
    HIMC context = ImmGetContext(editor);
    if (!context)
        return 0;
    DWORD mode = 0, sentence = 0;
    bool ready = ImmGetOpenStatus(context)
        && ImmGetConversionStatus(context, &mode, &sentence);
    bool matches = false;
    if (ready && stage == 0) {
        matches = ImmGetCompositionStringW(context, GCS_COMPSTR, nullptr, 0) == 0;
    } else if (ready) {
        Composition state{};
        if (ReadComposition(context, state) && state.input) {
            const wchar_t first = state.text[0];
            const bool seed = first == L'A' || first == L'a' || first == 0xff21 || first == 0xff41;
            if (stage == 1)
                matches = state.length == 1 && seed && state.cursor == 1;
            else if (stage <= 3)
                matches = state.length == 2 && seed && state.text[1] == symbol
                    && state.cursor == (stage == 2 ? 2 : 1);
            else
                matches = state.length == 1 && first == symbol
                    && state.cursor == (stage == 4 ? 0 : 1);
        }
    }
    ImmReleaseContext(editor, context);
    return matches && mode <= 0xff ? 0x100 | mode : 0;
}

HRESULT ModeCompartment(bool write, LONG& value) {
    if(!g_manager) return E_UNEXPECTED;
    ITfCompartmentMgr* manager=nullptr;
    HRESULT hr=g_manager->QueryInterface(IID_ITfCompartmentMgr,reinterpret_cast<void**>(&manager));
    if(FAILED(hr)) return hr;
    ITfCompartment* compartment=nullptr;
    hr=manager->GetCompartment(kConversionMode,&compartment);
    manager->Release();
    if(FAILED(hr)) return hr;
    VARIANT data{};
    if(write) { data.vt=VT_I4; data.lVal=value; hr=compartment->SetValue(g_client,&data); }
    else { hr=compartment->GetValue(&data); if(SUCCEEDED(hr) && data.vt==VT_I4) value=data.lVal; else if(SUCCEEDED(hr)) hr=E_UNEXPECTED; }
    compartment->Release();
    return hr;
}

void PrepareMode(HWND editor) {
    HIMC context=ImmGetContext(editor);
    bool open=context && ImmGetOpenStatus(context);
    if(context) ImmReleaseContext(editor,context);
    if(!open || g_restoreMode) return;
    LONG previous=0;
    HRESULT read=ModeCompartment(false,previous);
    LONG desired=0;
    HRESULT set=SUCCEEDED(read)?ModeCompartment(true,desired):read;
    LONG actual=-1;
    HRESULT after=ModeCompartment(false,actual);
    Log("TSF_MODE_PREKEY read=%08X before=%ld set=%08X after_hr=%08X after=%ld",
        static_cast<UINT>(read),previous,static_cast<UINT>(set),static_cast<UINT>(after),actual);
    if(SUCCEEDED(set)) { g_originalMode=previous; g_restoreMode=true; }
}

void RestoreMode() {
    if(!g_restoreMode) return;
    g_restoreMode=false;
    LONG value=g_originalMode;
    HRESULT hr=ModeCompartment(true,value);
    Log("TSF_MODE_RESTORE target=%ld hr=%08X",value,static_cast<UINT>(hr));
    QueueAudit();
}

void PrepareScope(HWND editor) {
    if(g_scopedEditor) return;
    HRESULT hr=SetInputScope(editor,IS_ALPHANUMERIC_HALFWIDTH);
    Log("INPUT_SCOPE_HALF hr=%08X",static_cast<UINT>(hr));
    if(SUCCEEDED(hr)) g_scopedEditor=editor;
}

void RestoreScope() {
    if(!g_scopedEditor) return;
    HRESULT hr=SetInputScope(g_scopedEditor,IS_DEFAULT);
    g_scopedEditor=nullptr;
    Log("INPUT_SCOPE_DEFAULT hr=%08X",static_cast<UINT>(hr));
    QueueAudit();
}

void ResetInputContext() {
    HWND editor=CurrentEditor();
    if(!editor) { Log("CONTEXT_RESET_SKIPPED no_editor=1"); return; }
    HIMC current=ImmGetContext(editor);
    if(!current) { Log("CONTEXT_RESET_NO_CONTEXT"); return; }
    if(g_createdContext && (editor!=g_contextEditor || current!=g_createdContext)) {
        ImmReleaseContext(editor,current); Log("CONTEXT_RESET_SKIPPED other_context=1"); return;
    }
    LONG length=ImmGetCompositionStringW(current,GCS_COMPSTR,nullptr,0);
    BOOL open=ImmGetOpenStatus(current);
    DWORD conversion=0,sentence=0;
    BOOL read=ImmGetConversionStatus(current,&conversion,&sentence);
    ImmReleaseContext(editor,current);
    if(length!=0 || !read) { Log("CONTEXT_RESET_SKIPPED chars_bytes=%ld mode_read=%d",length,read); return; }
    HIMC created=ImmCreateContext();
    if(!created) { Log("CONTEXT_CREATE_FAILED error=%lu",GetLastError()); return; }
    HIMC previous=ImmAssociateContext(editor,created);
    HIMC actual=ImmGetContext(editor);
    bool associated=actual==created;
    if(actual) ImmReleaseContext(editor,actual);
    if(!associated || previous!=current) { ImmAssociateContext(editor,previous); ImmDestroyContext(created); Log("CONTEXT_ASSOCIATE_FAILED"); return; }
    HIMC oldCreated=g_createdContext;
    g_contextEditor=editor;
    if(!oldCreated) g_originalContext=previous;
    g_createdContext=created;
    BOOL modeSet=ImmSetConversionStatus(created,conversion,sentence);
    BOOL openSet=ImmSetOpenStatus(created,open);
    Log("CONTEXT_RESET original=%p created=%p bytes_before=%ld mode_before=%lu open_before=%d mode_set=%d open_set=%d open_after=%d",
        previous,created,length,conversion,open,modeSet,openSet,ImmGetOpenStatus(created));
    if(oldCreated) Log("CONTEXT_REPLACED_OWN destroyed=%d",ImmDestroyContext(oldCreated));
    QueueAudit();
}

void PrepareAutomaticWidth(HWND editor) {
    g_autoShiftEligible=false;
    HIMC context=ImmGetContext(editor);
    if(!context) return;
    DWORD mode=0,sentence=0;
    BOOL open=ImmGetOpenStatus(context);
    BOOL read=ImmGetConversionStatus(context,&mode,&sentence);
    LONG bytes=ImmGetCompositionStringW(context,GCS_COMPSTR,nullptr,0);
    ImmReleaseContext(editor,context);
    if(!open || !read || (mode!=9 && mode!=25)) return;
    g_autoShiftEligible=true;
    g_autoJapaneseMode=mode;
    if(bytes==0) ResetInputContext();
}

void RestoreAutomaticJapanese() {
    g_autoShiftEligible=false;
    if(!g_autoRestoreJapanese) return;
    g_autoRestoreJapanese=false;
    HWND editor=CurrentEditor();
    HIMC context=editor?ImmGetContext(editor):nullptr;
    if(!context) return;
    DWORD mode=0,sentence=0;
    if(ImmGetOpenStatus(context) && ImmGetConversionStatus(context,&mode,&sentence)
        && (mode==0 || mode==8 || mode==16 || mode==24)) {
        BOOL set=ImmSetConversionStatus(context,g_autoJapaneseMode,sentence);
        Log("AUTO_JAPANESE_RESTORE target=%lu accepted=%d open=%d",g_autoJapaneseMode,set,ImmGetOpenStatus(context));
    }
    ImmReleaseContext(editor,context);
}

void RestoreInputContext() {
    if(!g_createdContext) return;
    if(IsWindow(g_contextEditor)) {
        HIMC actual=ImmGetContext(g_contextEditor);
        if(actual) ImmReleaseContext(g_contextEditor,actual);
        if(actual==g_createdContext) ImmAssociateContext(g_contextEditor,g_originalContext);
        actual=ImmGetContext(g_contextEditor);
        if(actual) ImmReleaseContext(g_contextEditor,actual);
        if(actual==g_createdContext) { Log("CONTEXT_RESTORE_FAILED still_associated=1"); return; }
    }
    BOOL released=ImmDestroyContext(g_createdContext);
    Log("CONTEXT_RESTORE destroyed=%d",released);
    g_createdContext=nullptr; g_originalContext=nullptr; g_contextEditor=nullptr;
}

bool NormalizeOwned(const wchar_t* text, ULONG length, wchar_t* result, bool& changed) {
    changed = false;
    if (!g_shiftWord || !length || length > g_expectedLength || length >= 256) return false;
    for (ULONG i=0; i<length; ++i) {
        wchar_t ch = text[i];
        if (ch >= 0xff21 && ch <= 0xff3a) { ch -= 0xfee0; changed=true; }
        else if (ch < 'A' || ch > 'Z') return false;
        if (ch != g_expected[i]) return false;
        result[i] = ch;
    }
    result[length]=0;
    return true;
}

void AuditImm(HWND editor, bool correct) {
    HIMC context = ImmGetContext(editor);
    if (!context) { Log("IMM_CONTEXT_FAILED error=%lu", GetLastError()); return; }
    DWORD conversion=0, sentence=0;
    BOOL status=ImmGetOpenStatus(context);
    BOOL modeRead=ImmGetConversionStatus(context, &conversion, &sentence);
    Composition before{};
    bool hasText=ReadComposition(context, before);
    Log("IMM open=%d mode_ok=%d mode=%lu chars=%ld first=%04X cursor=%ld input=%d commits=%lu",
        status, modeRead, conversion, hasText?before.length:0,
        hasText?static_cast<UINT>(before.text[0]):0, hasText?before.cursor:-1,
        hasText?before.input:0, g_commits);
    wchar_t normalized[256]; bool changed=false;
    if (correct && status && hasText && before.input && before.cursor==before.length
        && CurrentEditor()==editor && NormalizeOwned(before.text, before.length, normalized, changed) && changed) {
        DWORD commitsBefore=g_commits;
        BOOL sent=ImmSetCompositionStringW(context, SCS_SETSTR, normalized, before.length*2, nullptr, 0);
        Composition after{};
        bool read=ReadComposition(context, after);
        bool equal=read && after.length==before.length;
        for (LONG i=0; equal && i<after.length; ++i) if(after.text[i]!=normalized[i]) equal=false;
        Log("IMM_SETSTR sent=%d chars=%ld equal=%d input=%d commit_delta=%lu error=%lu",
            sent, read?after.length:0, equal, read?after.input:0, g_commits-commitsBefore, GetLastError());
        // A conversion-mode update is permitted only after actual composition began.
        if (sent && modeRead && (conversion==8 || conversion==24)) {
            BOOL modeSet=ImmSetConversionStatus(context, conversion & ~IME_CMODE_FULLSHAPE, sentence);
            Log("IMM_MODE_AFTER_COMPOSITION accepted=%d", modeSet);
        }
    }
    ImmReleaseContext(editor, context);
}

class EditSession final : public ITfEditSession {
    LONG refs_;
    ITfContext* context_;
    bool write_;
public:
    EditSession(ITfContext* context, bool write) : refs_(1), context_(context), write_(write) { context_->AddRef(); }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** result) override {
        if (!result) return E_POINTER;
        *result=nullptr;
        if (SameGuid(iid,kUnknown) || SameGuid(iid,IID_ITfEditSession)) {
            *result=static_cast<ITfEditSession*>(this); AddRef(); return S_OK;
        }
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return __sync_add_and_fetch(&refs_,1); }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG count=__sync_sub_and_fetch(&refs_,1);
        if (!count) { context_->Release(); this->~EditSession(); HeapFree(GetProcessHeap(),0,this); }
        return count;
    }
    HRESULT STDMETHODCALLTYPE DoEditSession(TfEditCookie cookie) override {
        ITfContextComposition* compositions=nullptr;
        HRESULT hr=context_->QueryInterface(IID_ITfContextComposition,reinterpret_cast<void**>(&compositions));
        if (FAILED(hr)) { Log("TSF_QI_COMPOSITION hr=%08X",static_cast<UINT>(hr)); return S_OK; }
        IEnumITfCompositionView* enumerator=nullptr;
        hr=compositions->EnumCompositions(&enumerator);
        compositions->Release();
        if (FAILED(hr)) { Log("TSF_ENUM_COMPOSITIONS hr=%08X",static_cast<UINT>(hr)); return S_OK; }
        ITfCompositionView* view=nullptr; ULONG fetched=0;
        hr=enumerator->Next(1,&view,&fetched);
        enumerator->Release();
        if (fetched!=1 || !view) { Log("TSF_NO_COMPOSITION hr=%08X",static_cast<UINT>(hr)); return S_OK; }
        ITfRange* range=nullptr;
        hr=view->GetRange(&range);
        view->Release();
        if (FAILED(hr)) { Log("TSF_GET_RANGE hr=%08X",static_cast<UINT>(hr)); return S_OK; }
        wchar_t text[256]; ULONG count=0;
        hr=range->GetText(cookie,0,text,255,&count);
        Log("TSF_TEXT hr=%08X chars=%lu first=%04X write=%d",static_cast<UINT>(hr),count,
            count?static_cast<UINT>(text[0]):0,write_);
        wchar_t normalized[256]; bool changed=false;
        HWND editor=CurrentEditor();
        HIMC context=editor?ImmGetContext(editor):nullptr;
        Composition imm{};
        bool owned=context && ReadComposition(context,imm) && imm.input && imm.cursor==imm.length;
        if(context) ImmReleaseContext(editor,context);
        if (write_ && SUCCEEDED(hr) && owned && NormalizeOwned(text,count,normalized,changed) && changed) {
            DWORD commitsBefore=g_commits;
            HRESULT changedHr=range->SetText(cookie,TF_ST_CORRECTION,normalized,count);
            wchar_t updated[256]; ULONG updatedCount=0;
            HRESULT readHr=range->GetText(cookie,0,updated,255,&updatedCount);
            bool equal=SUCCEEDED(readHr) && updatedCount==count;
            for(ULONG i=0;equal && i<count;++i) if(updated[i]!=normalized[i]) equal=false;
            Log("TSF_SET_TEXT hr=%08X read_hr=%08X equal=%d commit_delta=%lu",
                static_cast<UINT>(changedHr),static_cast<UINT>(readHr),equal,g_commits-commitsBefore);
        }
        range->Release();
        return S_OK;
    }
};

void AuditTsf(bool write) {
    if (!g_manager || !g_activated) { Log("TSF_UNAVAILABLE"); return; }
    ITfDocumentMgr* document=nullptr;
    HRESULT hr=g_manager->GetFocus(&document);
    if (FAILED(hr) || !document) { Log("TSF_NO_FOCUS hr=%08X",static_cast<UINT>(hr)); return; }
    ITfContext* context=nullptr;
    hr=document->GetTop(&context);
    document->Release();
    if (FAILED(hr) || !context) { Log("TSF_NO_CONTEXT hr=%08X",static_cast<UINT>(hr)); return; }
    void* memory=HeapAlloc(GetProcessHeap(),HEAP_ZERO_MEMORY,sizeof(EditSession));
    if (!memory) { context->Release(); return; }
    EditSession* session=new(memory) EditSession(context,write);
    HRESULT sessionResult=E_FAIL;
    hr=context->RequestEditSession(g_client,session,TF_ES_ASYNC|(write?TF_ES_READWRITE:TF_ES_READ),&sessionResult);
    Log("TSF_REQUEST hr=%08X session_hr=%08X write=%d",static_cast<UINT>(hr),static_cast<UINT>(sessionResult),write);
    session->Release();
    context->Release();
}

void Audit() {
    HWND editor=CurrentEditor();
    if (!editor) return;
    g_busy=true;
    AuditImm(editor,g_mode==2);
    AuditTsf(g_mode==1);
    g_busy=false;
}

void SetMode(int mode);
LRESULT CALLBACK ProbeWindowProc(HWND window, UINT message, WPARAM w, LPARAM l) {
    if(message==kAuditMessage) { g_pending=false; Audit(); return 0; }
    if(message==kResetContextMessage) { SetMode(0); ResetInputContext(); return 0; }
    if(message==kCheckSymbolStageMessage)
        return CheckSymbolStage(reinterpret_cast<HWND>(l), w);
    return DefWindowProcW(window,message,w,l);
}

LRESULT CALLBACK GetMessageHook(int code, WPARAM w, LPARAM l) {
    if(code>=0 && w==PM_REMOVE) {
        MSG* message=reinterpret_cast<MSG*>(l);
        if(IsEditor(message->hwnd) && message->message==WM_KEYDOWN) {
            UINT key=static_cast<UINT>(message->wParam);
            if(key==VK_PROCESSKEY) key=ImmGetVirtualKey(message->hwnd);
            if(key==VK_F11) {
                message->message=WM_NULL;
                SetMode(g_mode==5?0:5);
                return CallNextHookEx(g_getHook,code,w,l);
            }
            if(key==VK_F12) {
                message->message=WM_NULL;
                PostMessageW(g_window,kResetContextMessage,0,0);
                return CallNextHookEx(g_getHook,code,w,l);
            }
            bool shift=(GetKeyState(VK_SHIFT)&0x8000)!=0;
            bool command=(GetKeyState(VK_CONTROL)&0x8000)||(GetKeyState(VK_MENU)&0x8000)
                ||(GetKeyState(VK_LWIN)&0x8000)||(GetKeyState(VK_RWIN)&0x8000);
            if(g_mode==3 && !command &&
                (key==VK_SHIFT || key==VK_LSHIFT || key==VK_RSHIFT)) PrepareMode(message->hwnd);
            if(g_mode==4 && !command &&
                (key==VK_SHIFT || key==VK_LSHIFT || key==VK_RSHIFT)) PrepareScope(message->hwnd);
            if(g_mode==5 && !command &&
                (key==VK_SHIFT || key==VK_LSHIFT || key==VK_RSHIFT)) PrepareAutomaticWidth(message->hwnd);
            if(key>='A' && key<='Z' && shift && !command && !(GetKeyState(VK_CAPITAL)&1)) {
                if(!g_shiftWord) { g_expectedLength=0; ++g_session; }
                g_shiftWord=true;
                g_editor=message->hwnd;
                if(g_expectedLength<255) g_expected[g_expectedLength++]=static_cast<wchar_t>(key);
                g_expected[g_expectedLength]=0;
                if(g_mode==3) PrepareMode(message->hwnd);
                if(g_mode==5 && g_autoShiftEligible) g_autoRestoreJapanese=true;
                QueueAudit();
            } else if(key!=VK_SHIFT && key!=VK_LSHIFT && key!=VK_RSHIFT) {
                g_shiftWord=false;
                g_expectedLength=0;
            }
            QueueAudit();
        }
        if(IsEditor(message->hwnd) && message->message==WM_KEYUP) QueueAudit();
        if(IsEditor(message->hwnd) && message->message==WM_KEYUP &&
            (message->wParam==VK_SHIFT || message->wParam==VK_LSHIFT || message->wParam==VK_RSHIFT)
            && !(GetKeyState(VK_SHIFT)&0x8000)) { RestoreMode(); RestoreScope(); RestoreAutomaticJapanese(); }
    }
    return CallNextHookEx(g_getHook,code,w,l);
}

LRESULT CALLBACK CallWindowHook(int code, WPARAM w, LPARAM l) {
    if(code>=0) {
        CWPSTRUCT* message=reinterpret_cast<CWPSTRUCT*>(l);
        if(IsEditor(message->hwnd)) {
            if(message->message==WM_IME_COMPOSITION && (message->lParam&GCS_RESULTSTR)) {
                ++g_commits;
                Log("IME_RESULT flags=%08X",static_cast<UINT>(message->lParam));
            }
            if(message->message==WM_IME_COMPOSITION && (message->lParam&GCS_COMPSTR)) {
                Log("IME_COMPOSITION flags=%08X shift_word=%d",static_cast<UINT>(message->lParam),g_shiftWord);
                QueueAudit();
            }
        }
    }
    return CallNextHookEx(g_callHook,code,w,l);
}

void SetMode(int mode) { g_mode=mode; Log("MODE value=%d",mode); }
} // namespace

extern "C" __declspec(dllexport) void TsfProbeStop();

extern "C" __declspec(dllexport) void TsfProbeStart() {
    if(g_window) return;
    wchar_t host[MAX_PATH];
    GetModuleFileNameW(nullptr,host,MAX_PATH);
    const wchar_t* name=host;
    for(const wchar_t* p=host;*p;++p) if(*p=='\\') name=p+1;
    if(lstrcmpiW(name,L"sakura_tsf_probe.exe")!=0) return;
    GetModuleFileNameW(g_module,g_logPath,MAX_PATH);
    wchar_t* tail=g_logPath;
    for(wchar_t* p=g_logPath;*p;++p) if(*p=='\\') tail=p+1;
    lstrcpyW(tail,L"probe.log");
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,reinterpret_cast<LPCWSTR>(&TsfProbeStart),&g_hold);
    Log("START pointer_bits=%u default_mode=audit",static_cast<UINT>(sizeof(void*)*8));
    HRESULT init=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    g_initializedCom=SUCCEEDED(init);
    HRESULT hr=CoCreateInstance(kThreadMgr,nullptr,CLSCTX_INPROC_SERVER,IID_ITfThreadMgr,reinterpret_cast<void**>(&g_manager));
    Log("TSF_CREATE hr=%08X",static_cast<UINT>(hr));
    if(SUCCEEDED(hr)) {
        hr=g_manager->Activate(&g_client);
        g_activated=SUCCEEDED(hr);
        Log("TSF_ACTIVATE hr=%08X client=%lu",static_cast<UINT>(hr),g_client);
    }
    WNDCLASSW klass{};
    klass.lpfnWndProc=ProbeWindowProc;
    klass.hInstance=g_module;
    klass.lpszClassName=kProbeClass;
    RegisterClassW(&klass);
    g_window=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_NOACTIVATE,kProbeClass,L"TSF probe helper",WS_POPUP,
        0,0,0,0,nullptr,nullptr,g_module,nullptr);
    g_getHook=SetWindowsHookExW(WH_GETMESSAGE,GetMessageHook,nullptr,GetCurrentThreadId());
    g_callHook=SetWindowsHookExW(WH_CALLWNDPROC,CallWindowHook,nullptr,GetCurrentThreadId());
    Log("HOOKS window=%p get=%p call=%p error=%lu",g_window,g_getHook,g_callHook,GetLastError());
}

extern "C" __declspec(dllexport) void TsfProbeAudit() { TsfProbeStart(); SetMode(0); QueueAudit(); }
extern "C" __declspec(dllexport) void TsfProbeEnableTsf() { TsfProbeStart(); SetMode(1); }
extern "C" __declspec(dllexport) void TsfProbeEnableImm() { TsfProbeStart(); SetMode(2); }
extern "C" __declspec(dllexport) void TsfProbeEnableMode() { TsfProbeStart(); SetMode(3); }
extern "C" __declspec(dllexport) void TsfProbeEnableScope() { TsfProbeStart(); SetMode(4); }
extern "C" __declspec(dllexport) void TsfProbeResetContext() { TsfProbeStart(); SetMode(0); ResetInputContext(); }
extern "C" __declspec(dllexport) void TsfProbeStop() {
    RestoreMode();
    RestoreScope();
    RestoreInputContext();
    if(g_getHook) UnhookWindowsHookEx(g_getHook);
    if(g_callHook) UnhookWindowsHookEx(g_callHook);
    g_getHook=nullptr; g_callHook=nullptr;
    if(g_window) DestroyWindow(g_window);
    g_window=nullptr;
    if(g_manager) { if(g_activated) g_manager->Deactivate(); g_manager->Release(); }
    g_manager=nullptr; g_activated=false;
    if(g_initializedCom) CoUninitialize();
    g_initializedCom=false;
    Log("STOP");
    if(g_hold) { HMODULE hold=g_hold; g_hold=nullptr; FreeLibrary(hold); }
}

extern "C" BOOL WINAPI DllMain(HINSTANCE module, DWORD reason, LPVOID) {
    if(reason==DLL_PROCESS_ATTACH) { g_module=module; DisableThreadLibraryCalls(module); }
    return TRUE;
}
