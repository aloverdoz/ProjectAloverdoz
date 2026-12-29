#include "gdextension_interface.h"
#include <stdlib.h>
#include <math.h>
#include <string.h>

// The caller only supplies closed, single-inlet belts. Each slot can have
// at most one waiting upstream neighbour and one live scheduled event.
enum { ITEM, ENTRY, FREE_AT, PASSED, DUE, WAIT, ORDER, PERIOD, WIDTH };
enum { STEPS=40, LIMIT=80 };
typedef struct { int index, next; double order; } Event;
static int cmp(const void *a,const void *b) {
    double x=((const Event*)a)->order,y=((const Event*)b)->order;
    return (x>y)-(x<y);
}
typedef struct {int first,last;} Queue;
static void push(Queue *q, Event *e,int i) {
    e[i].next=-1;
    if(q->first<0) q->first=i; else e[q->last].next=i;
    q->last=i;
}

static void advance(double *buf,int64_t len) {
    if(len<2) return;
    int cached=buf[1]>0;
    buf[1]=0;
    if((len-2)%(WIDTH+1) || len>10000002 || !isfinite(buf[0]) || buf[0]<0 || buf[0]>1e10) return;
    int n=(int)((len-2)/(WIDTH+1));
    if(n<3) return;
    double *s=buf+2, *out=s+n*WIDTH;
    Event *e=calloc(n,sizeof(Event));
    if(!e) return;
    Queue queues[LIMIT+1];
    for(int k=0;k<=LIMIT;k++) queues[k].first=queues[k].last=-1;
    for(int i=0;i<n;i++) {
        double *b=s+i*WIDTH;
        if(cached){
            b[PASSED]=0;
            if(b[DUE]>0) b[DUE]-=STEPS;
        }
        for(int j=0;j<WIDTH;j++) if(!isfinite(b[j])) goto done;
        if(b[DUE]!=-1 && (b[DUE]<1 || b[DUE]>STEPS || trunc(b[DUE])!=b[DUE])) goto done;
        if(b[PERIOD]<=0 || b[PERIOD]>.039 || b[ENTRY]>buf[0]+.000002) goto done;
        e[i].index=i;
        e[i].order=b[ORDER];
    }
    qsort(e,n,sizeof(Event),cmp);
    for(int j=0;j<n;j++){
        int i=e[j].index, k=(int)s[i*WIDTH+DUE];
        if(k>0) push(&queues[k],e,i);
    }
    double now=buf[0];
    for(int k=1;k<=STEPS;k++){
        now+=.001;
        for(int i=queues[k].first,next;i>=0;i=next){
            next=e[i].next;
            double *b=s+i*WIDTH;
            b[DUE]=-1;
            if(!b[ITEM]) continue;
            double end=b[ENTRY]+b[PERIOD];
            if(now+.000001<end){
                int when=k+(int)fmax(1,ceil((end-now)/.001-.001));
                if(when>LIMIT) goto done;
                b[DUE]=when; push(&queues[when],e,i);
                continue;
            }
            int j=(i+1)%n;
            double *t=s+j*WIDTH;
            if(t[ITEM]){ t[WAIT]=1; continue; }
            if(t[DUE]!=-1 || t[WAIT]) goto done;
            t[ITEM]=b[ITEM];
            t[ENTRY]=(end>=0 && end>now-.08)?end:now;
            int when=k+(int)fmax(1,ceil((t[ENTRY]+t[PERIOD]-now)/.001-.001));
            if(when>LIMIT) goto done;
            t[DUE]=when; push(&queues[when],e,j);
            b[ITEM]=0; b[PASSED]+=1; b[FREE_AT]=fmin(now,end);
            if(b[WAIT]){
                int prev=(i+n-1)%n;
                double *p=s+prev*WIDTH;
                if(!p[ITEM] || p[DUE]!=-1) goto done;
                b[WAIT]=0; p[DUE]=k+1; push(&queues[k+1],e,prev);
            }
        }
    }
    int count=0;
    for(int k=STEPS+1;k<=LIMIT;k++)
        for(int i=queues[k].first;i>=0;i=e[i].next) {s[i*WIDTH+ORDER]=count;out[count++]=i;}
    buf[0]=now;
    buf[1]=count+1;
done:
    free(e);
}

#define P GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY
static GDExtensionClassLibraryPtr lib;
static GDExtensionInterfaceGetProcAddress api;
#define GET(T,N) ((GDExtensionInterface##T)api(N))
static void *name, *parent, *method, *arg, *sz;
static GDExtensionPtrBuiltInMethod size_of;
static GDExtensionVariantGetInternalPtrFunc internal;
static void solve(void *arr){
    int64_t n=0;
    size_of(arr,NULL,&n,0);
    if(n>0) advance(GET(PackedFloat64ArrayOperatorIndex,"packed_float64_array_operator_index")(arr,0),n);
}
static void call(void *data,void *instance,const void *const *args,GDExtensionInt argc,void *ret,GDExtensionCallError *err){
    if(argc!=1 || GET(VariantGetType,"variant_get_type")(args[0])!=P){
        err->error=GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        err->argument=0; err->expected=P; return;
    }
    GET(VariantNewCopy,"variant_new_copy")(ret,args[0]);
    solve(internal(ret));
    err->error=GDEXTENSION_CALL_OK;
}
static void ptrcall(void *data,void *instance,const void *const *args,void *ret){
    GET(VariantGetPtrDestructor,"variant_get_ptr_destructor")(P)(ret);
    GET(VariantGetPtrConstructor,"variant_get_ptr_constructor")(P,1)(ret,args);
    solve(ret);
}
static void init(void *userdata,GDExtensionInitializationLevel level){
    if(level!=GDEXTENSION_INITIALIZATION_SCENE) return;
    GDExtensionInterfaceStringNameNewWithLatin1Chars sn=GET(StringNameNewWithLatin1Chars,"string_name_new_with_latin1_chars");
    sn(&name,"FrontierRings",0);sn(&method,"step",0);sn(&parent,"Object",0);
    sn(&arg,"state",0);sn(&sz,"size",0);
    size_of=GET(VariantGetPtrBuiltinMethod,"variant_get_ptr_builtin_method")(P,&sz,3173160232LL);
    internal=GET(GetVariantGetInternalPtrFunc,"variant_get_ptr_internal_getter")(P);
    GDExtensionClassCreationInfo4 info={.is_abstract=1,.is_exposed=1};
    GET(ClassdbRegisterExtensionClass4,"classdb_register_extension_class4")(lib,&name,&parent,&info);
    void *empty=NULL;
    GDExtensionPropertyInfo prop={.type=P,.name=&arg,.class_name=&empty,.hint_string=&empty,.usage=6};
    GDExtensionClassMethodArgumentMetadata md=0;
    GDExtensionClassMethodInfo m={.name=&method,.call_func=call,.ptrcall_func=ptrcall,
        .method_flags=GDEXTENSION_METHOD_FLAG_NORMAL|GDEXTENSION_METHOD_FLAG_STATIC,
        .has_return_value=1,.return_value_info=&prop,.argument_count=1,.arguments_info=&prop,.arguments_metadata=&md};
    GET(ClassdbRegisterExtensionClassMethod,"classdb_register_extension_class_method")(lib,&name,&m);
}
static void fini(void *userdata,GDExtensionInitializationLevel level){
    if(level!=GDEXTENSION_INITIALIZATION_SCENE) return;
    GET(ClassdbUnregisterExtensionClass,"classdb_unregister_extension_class")(lib,&name);
    GDExtensionPtrDestructor drop=GET(VariantGetPtrDestructor,"variant_get_ptr_destructor")(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    drop(&arg);drop(&sz);drop(&parent);drop(&method);drop(&name);
}
#ifdef _WIN32
__declspec(dllexport)
#endif
GDExtensionBool rings_init(GDExtensionInterfaceGetProcAddress fn,GDExtensionClassLibraryPtr library,GDExtensionInitialization *cfg){
    lib=library;api=fn;
    cfg->minimum_initialization_level=GDEXTENSION_INITIALIZATION_SCENE;
    cfg->initialize=init;cfg->deinitialize=fini;cfg->userdata=NULL;
    return 1;
}
