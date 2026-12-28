// Compiles one primitive of prim.glsl with Mesa on a Raspberry Pi 5 and
// draws one box with it. `make-programs.py` runs it and reads what Mesa
// prints. Copyright (c) 2026 Jeremy Collins, SPDX-License-Identifier: BSD-2-Clause
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl31.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static GLuint shader(GLenum kind, const char *s) {
    GLuint x = glCreateShader(kind);
    glShaderSource(x, 1, &s, 0);
    glCompileShader(x);
    GLint ok;
    glGetShaderiv(x, GL_COMPILE_STATUS, &ok);
    if (!ok) { char b[2000]; glGetShaderInfoLog(x, sizeof b, 0, b); fprintf(stderr, "ERROR %s\n", b); exit(1); }
    return x;
}
int main(int n, char **v) {
    static char body[20000], text[21000];
    FILE *f = fopen(v[1], "r");
    fread(body, 1, sizeof body - 1, f);
    sprintf(text, "#version 310 es\n#extension GL_EXT_shader_framebuffer_fetch : require\n#define %s\n%s", v[2], body);
    PFNEGLGETPLATFORMDISPLAYEXTPROC get = (void *)eglGetProcAddress("eglGetPlatformDisplayEXT");
    EGLDisplay d = get(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, 0);
    eglInitialize(d, 0, 0);
    eglBindAPI(EGL_OPENGL_ES_API);
    EGLint want[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
    eglMakeCurrent(d, EGL_NO_SURFACE, EGL_NO_SURFACE, eglCreateContext(d, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, want));
    GLuint t, b, m;
    glGenTextures(1, &t);
    glBindTexture(GL_TEXTURE_2D, t);
    glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8UI, 128, 128);
    glGenFramebuffers(1, &b);
    glBindFramebuffer(GL_FRAMEBUFFER, b);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, t, 0);
    glViewport(0, 0, 128, 128);
    glGenBuffers(1, &m);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, m);
    glBufferData(GL_SHADER_STORAGE_BUFFER, 1 << 16, 0, GL_STATIC_DRAW);
    GLuint p = glCreateProgram();
    glAttachShader(p, shader(GL_VERTEX_SHADER, "#version 310 es\nin vec2 p;void main(){gl_Position=vec4(p,0,1);}"));
    glAttachShader(p, shader(GL_FRAGMENT_SHADER, text));
    glLinkProgram(p);
    glUseProgram(p);
    GLuint u[26];
    for (int i = 0; i < 26; i++) u[i] = 1;
    glUniform1uiv(glGetUniformLocation(p, "u"), 26, u);
    GLuint back[4] = {0x11, 0x22, 0x33, 0x44};
    glClearBufferuiv(GL_COLOR, 0, back);
    float q[] = {-.5, -.5, .5, -.5, -.5, .5, .5, .5};
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, 0, 0, q);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    glFinish();
    if (glGetError()) { fprintf(stderr, "ERROR gl\n"); return 1; }
}
