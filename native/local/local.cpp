#include <jni.h>
#include <llama.h>
#include <atomic>
#include <algorithm>
#include <memory>
#include <string>
#include <vector>
#include <mutex>

static std::atomic<bool> cancelled{false};
static std::mutex generation;
static bool aborting(void*) { return cancelled.load(); }
static std::string bytes(JNIEnv* env,jbyteArray input) {
    std::string out(env->GetArrayLength(input), '\0');
    env->GetByteArrayRegion(input,0,out.size(),reinterpret_cast<jbyte*>(out.data()));
    return out;
}
extern "C" JNIEXPORT void JNICALL
Java_com_fluxai_flux_1ai_LocalRuntime_nativeCancel(JNIEnv*, jobject) { cancelled.store(true); }
extern "C" JNIEXPORT void JNICALL
Java_com_fluxai_flux_1ai_LocalRuntime_nativeReset(JNIEnv*, jobject) { cancelled.store(false); }
static size_t complete_utf8(const std::string& s) {
    if(s.empty()) return 0;
    size_t i=s.size()-1;
    while(i>0&&(static_cast<unsigned char>(s[i])&0xc0)==0x80) --i;
    unsigned char c=s[i];
    size_t n=(c<0x80)?1:((c&0xe0)==0xc0)?2:((c&0xf0)==0xe0)?3:((c&0xf8)==0xf0)?4:1;
    return s.size()-i<n?i:s.size();
}
extern "C" JNIEXPORT jint JNICALL
Java_com_fluxai_flux_1ai_LocalRuntime_nativeGenerate(JNIEnv* env,jobject self,jbyteArray model_path,
    jbyteArray raw_prompt,jint max_tokens,jfloat temperature,jint threads) {
    std::unique_lock<std::mutex> lock(generation,std::try_to_lock);
    if(!lock.owns_lock())return -8;
    if(cancelled.load())return 1;
    static std::once_flag init;
    std::call_once(init,[]{llama_backend_init();});
    const auto path=bytes(env,model_path), prompt=bytes(env,raw_prompt);
    auto mp=llama_model_default_params();
    mp.n_gpu_layers=0;mp.load_mode=LLAMA_LOAD_MODE_MMAP;
    std::unique_ptr<llama_model,decltype(&llama_model_free)> model(llama_model_load_from_file(path.c_str(),mp),llama_model_free);
    if(!model)return -1;
    if(cancelled.load())return 1;
    auto cp=llama_context_default_params();
    cp.n_ctx=2048;cp.n_batch=256;cp.n_ubatch=128;cp.n_threads=threads;cp.n_threads_batch=threads;
    std::unique_ptr<llama_context,decltype(&llama_free)> context(llama_init_from_model(model.get(),cp),llama_free);
    if(!context)return -2;
    llama_set_abort_callback(context.get(),aborting,nullptr);
    auto* vocab=llama_model_get_vocab(model.get());
    int n=llama_tokenize(vocab,prompt.data(),prompt.size(),nullptr,0,false,true);
    if(n>=0||n<-2048)return -3;
    std::vector<llama_token> tokens(-n);
    n=llama_tokenize(vocab,prompt.data(),prompt.size(),tokens.data(),tokens.size(),false,true);
    if(n<=0||n+32>2048)return -3;
    max_tokens=std::min<int>(std::clamp<int>(max_tokens,1,512),2048-n);
    for(int offset=0;offset<n;offset+=256) {
        if(cancelled.load()) return 1;
        int count=std::min(256,n-offset);
        if(llama_decode(context.get(),llama_batch_get_one(tokens.data()+offset,count))!=0)return cancelled.load()?1:-4;
    }
    auto chain=llama_sampler_chain_default_params();
    std::unique_ptr<llama_sampler,decltype(&llama_sampler_free)> sampler(llama_sampler_chain_init(chain),llama_sampler_free);
    if(temperature<=0.01f)llama_sampler_chain_add(sampler.get(),llama_sampler_init_greedy());
    else {
        llama_sampler_chain_add(sampler.get(),llama_sampler_init_top_k(40));
        llama_sampler_chain_add(sampler.get(),llama_sampler_init_top_p(0.9f,1));
        llama_sampler_chain_add(sampler.get(),llama_sampler_init_temp(temperature));
        llama_sampler_chain_add(sampler.get(),llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
    }
    jclass cls=env->GetObjectClass(self);
    jmethodID callback=env->GetMethodID(cls,"onNativeChunk","([B)V");
    if(!callback)return -5;
    std::string pending;
    for(int i=0;i<max_tokens&&!cancelled.load();++i) {
        llama_token token=llama_sampler_sample(sampler.get(),context.get(),-1);
        if(llama_vocab_is_eog(vocab,token))break;
        std::vector<char> piece(256);
        int len=llama_token_to_piece(vocab,token,piece.data(),piece.size(),0,false);
        if(len<0){piece.resize(-len);len=llama_token_to_piece(vocab,token,piece.data(),piece.size(),0,false);}
        if(len>0)pending.append(piece.data(),len);
        size_t complete=complete_utf8(pending);
        if(complete>0){
            jbyteArray value=env->NewByteArray(complete);
            env->SetByteArrayRegion(value,0,complete,reinterpret_cast<const jbyte*>(pending.data()));
            env->CallVoidMethod(self,callback,value);env->DeleteLocalRef(value);
            if(env->ExceptionCheck())return -5;
            pending.erase(0,complete);
        }
        if(i+1<max_tokens&&llama_decode(context.get(),llama_batch_get_one(&token,1))!=0)
            return cancelled.load()?1:-4;
    }
    return cancelled.load()?1:0;
}


